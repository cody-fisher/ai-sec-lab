# Lab 2 experiments (steps 5–10)

Run on the router in an SSM session as root (`sudo -i`). Each step says what
it proves, what to run and what to expect. "Measured" values are from the
2026-12-01 run.

## Setup (once per SSM session)

`render-router.sh` prints `T1_AWS`, `T2_AWS` and `SRC` at the end; `DST` is
`terraform output -raw cloud_instance_private_ip`.

```bash
T1_AWS=169.254.x.1   # tunnel 1 AWS inside IP / BGP neighbor (vti1)
T2_AWS=169.254.y.1   # tunnel 2 AWS inside IP / BGP neighbor (vti2)
SRC=172.16.1.x       # router private IP
DST=10.0.1.x         # cloud ping target

# Reply counters per VTI: iptables rules with no target only count. Reset by
# re-creating them (`iptables -Z` fails with iptables-nft 1.8.10).
ctr_reset() { for v in vti1 vti2; do
  iptables -D INPUT -i $v -p icmp --icmp-type echo-reply 2>/dev/null
  iptables -I INPUT -i $v -p icmp --icmp-type echo-reply; done; }
ctr_show() { iptables -L INPUT -n -v | grep vti; }   # -n prints "icmptype 0", so grep vti
# 8 flows: 8 extra sources x 3 pings = 24 replies
flows() { for i in $(seq 1 8); do ping -c 3 -q -I 172.16.200.$i $DST >/dev/null; done; }
```

Once per router (they survive new sessions): the 8 extra source addresses,
inside 172.16.0.0/16 so the cloud SG and the TGW route cover them.

```bash
for i in $(seq 1 8); do ip addr add 172.16.200.$i/32 dev lo; done
```

Save the block above as `/root/lab-helpers.sh` and `source` it in each new
session.

**Which tunnel does AWS use?** The TGW route table shows the VPN *attachment*,
never the tunnel. Echo *replies* come from AWS, so count them per VTI:
`ctr_reset; flows; ctr_show`. For a single flow or per-source detail, use
`tcpdump -ni any -c 24 'icmp[icmptype] = icmp-echoreply'` (always with `-c`:
BGP keepalives never stop). VPN console → **Tunnel details** shows each
tunnel's status and BGP route count.

Notes for the commands below:

- `vtysh` doesn't expand shell variables; type the IPs in.
- `ipsec up/down` return before the tunnel is up. Check with
  `ipsec statusall | cat`, and after a tunnel comes back, `clear ip bgp <T_AWS>`
  so FRR reconnects now instead of in up to 120 s.
- Back to baseline at any time: re-run `/root/render-router.sh`.

---

## Step 5: baseline

**Goal:** both tunnels and BGP sessions up; the TGW learns 172.16.0.0/16 by
propagation.

```bash
vtysh -c 'show ip bgp summary'      # 2 neighbors, PfxRcd 1, PfxSnt 1
vtysh -c "show ip bgp neighbors $T1_AWS advertised-routes"   # only 172.16.0.0/16 (ONPREM-OUT)
ip route show 10.0.0.0/16           # 2 next hops: vti1, vti2
ping -c 5 -I $SRC $DST
ctr_reset; flows; ctr_show          # ECMP off: all 24 on one VTI
```

Expect: TGW route table `172.16.0.0/16`, **Propagated**, VPN attachment.

## Step 6: failover and ECMP

**Goal:** measure how long traffic takes to move when a tunnel dies, cleanly
and silently; then see ECMP spread flows across both tunnels.

First find the **active** tunnel (`ctr_reset; flows; ctr_show`) and break that
one. Breaking the idle tunnel shows nothing: the TGW doesn't fail back after a
failover, so the active tunnel isn't always tunnel 1.

Second session, keep running through each test:

```bash
ping -D -O -i 0.2 -I $SRC $DST   # -D timestamps; -O prints "no answer yet" per lost reply
```

**6a, clean:** `ipsec down Tunnel1` (or Tunnel2). Restore with `ipsec up`, then
`vtysh -c 'clear ip bgp <T_AWS>'`.

**6b, the path dies:** nothing tells BGP; timers decide.

```bash
T=<active tunnel outside IP>     # from: grep right= /etc/ipsec.conf
iptables -I OUTPUT -d $T -j DROP
# ...replies back on the other tunnel for a few seconds, then:
iptables -D OUTPUT -d $T -j DROP
```

Restore: `ipsec down TunnelN; ipsec up TunnelN`, `clear ip bgp <T_AWS>`, until
both neighbors show `1` again. After a silent failure AWS can take a minute or
two to accept the new IKE_SA.

Expect: the router switches at once; the return path waits for AWS.

- Measured 6a: **50.1 s**. AWS logged the IKE DELETE at once but kept BGP until
  its 30 s hold timer expired, then the TGW took ~20 s more.
- Measured 6b: **≈ 26 s** (silent drop on the active tunnel).
- The tunnel logs (`/ans-labs/lab2-vpn/vpn-tunnels`, IKE and BGP streams per
  tunnel) show each stage. Copy what you want before `terraform destroy`.

**6c, ECMP:** run `ctr_reset; flows; ctr_show` with ECMP off, then TGW console
→ Modify transit gateway → **VPN ECMP support** on, wait for *Available*, run
it again.

Expect: off, 24 on one VTI; on, split in multiples of 3 (one source = one flow
= one tunnel). Measured: 24/0, then 9/15. Leave ECMP on for steps 7–8.

## Step 7: longer prefixes (tunnel 1 only)

**Goal:** a more specific prefix on one tunnel pulls all return traffic onto
it, even with ECMP on.

```text
vtysh
configure terminal
ip route 172.16.0.0/17 blackhole
ip route 172.16.128.0/17 blackhole
ip prefix-list SLASH17 seq 5 permit 172.16.0.0/17
ip prefix-list SLASH17 seq 10 permit 172.16.128.0/17
route-map T2-OUT deny 10
 match ip address prefix-list SLASH17
exit
route-map T2-OUT permit 20
exit
router bgp 65000
 address-family ipv4 unicast
  network 172.16.0.0/17
  network 172.16.128.0/17
  neighbor <T2_AWS> route-map T2-OUT out
 exit-address-family
end
clear ip bgp * soft out
show ip bgp neighbors <T1_AWS> advertised-routes
show ip bgp neighbors <T2_AWS> advertised-routes
```

The blackhole routes put the /17s in the RIB so `network` can advertise them;
the real /24 and the `lo` addresses are more specific. `ONPREM-OUT` (`le 24`)
already lets the /17s through.

Expect:

- advertised-routes: T1 has the /16 + both /17s; T2 has only the /16.
- TGW route table: the two /17s appear (Propagated, VPN attachment) next to the
  /16.
- `ctr_reset; flows; ctr_show`: all 24 on **vti1**, ECMP on. The 8 sources fall
  in 172.16.128.0/17. Longest prefix wins before ECMP or AS_PATH. Measured: 24/0.

Remove (then `flows` should split again):

```text
vtysh
configure terminal
router bgp 65000
 address-family ipv4 unicast
  no network 172.16.0.0/17
  no network 172.16.128.0/17
  no neighbor <T2_AWS> route-map T2-OUT out
 exit-address-family
exit
no route-map T2-OUT
no ip prefix-list SLASH17
no ip route 172.16.0.0/17 blackhole
no ip route 172.16.128.0/17 blackhole
end
clear ip bgp * soft out
```

## Step 8: AS_PATH prepend on tunnel 2

**Goal:** the same prefix with a longer AS_PATH makes AWS prefer the other
tunnel, and unequal paths stop ECMP.

```text
vtysh
configure terminal
route-map PREPEND permit 10
 set as-path prepend 65000 65000
exit
router bgp 65000
 address-family ipv4 unicast
  neighbor <T2_AWS> route-map PREPEND out
 exit-address-family
end
clear ip bgp * soft out
show ip bgp neighbors <T2_AWS> advertised-routes    # Path: 65000 65000 i
```

Expect:

- T2 advertises `65000 65000 i`; AWS receives `65000 65000 65000` (FRR adds
  its own AS on send). T1 stays `i` (AWS sees `65000`).
- TGW route table: unchanged, one /16 → VPN attachment. AS_PATH isn't shown.
- `ctr_reset; flows; ctr_show` (after 10–20 s): all 24 on **vti1**, ECMP on.
  Measured: 24/0.

Remove:

```text
vtysh
configure terminal
router bgp 65000
 address-family ipv4 unicast
  no neighbor <T2_AWS> route-map PREPEND out
 exit-address-family
exit
no route-map PREPEND
end
clear ip bgp * soft out
```

## Step 9: static beats propagated (console)

**Goal:** a static TGW route overrides a propagated one for the same prefix,
even a blackhole, while BGP stays up.

1. TGW route table → Create static route: `172.16.0.0/16`, **Blackhole**.
2. The table now shows only the static route (type Static, state Blackhole).
   The console **hides** the propagated /16 while it's overridden; Tunnel
   details still show 1 BGP route per tunnel.
3. `ctr_reset; flows; ctr_show` → 0/0; `ping -I $SRC $DST` fails;
   `show ip bgp summary` still shows both sessions up. Requests reach the
   cloud; the TGW drops the replies.
4. Delete the static route. The propagated /16 reappears; the first flow or
   two can still be lost while it does.

This applies to the **same** prefix. A propagated *longer* prefix would still
win over a static /16 (longest prefix is checked first).

## Step 10: static VPN, AWS picks the tunnel

**Goal:** without BGP, AWS chooses the active tunnel and you can't steer it;
only a tunnel failure moves traffic.

Console (an existing VPN's routing type can't be changed):

1. New VPN `lab2-vpn-static`: same TGW and customer gateway, routing
   **Static**, tunnel activity log on (no BGP log). Tag its attachment
   `lab2-tgw-attach-vpn-static`. Download its config (Generic, ikev2).
2. Delete `lab2-vpn-bgp` so you don't pay for two VPNs.
3. TGW route table → static route `172.16.0.0/16` → `lab2-tgw-attach-vpn-static`.

Router:

```bash
umask 077; nano /root/vpn.env   # VPN_MODE=static + the new outside IPs, PSKs, inside CIDRs
/root/render-router.sh          # stops FRR; vti1/vti2 with the new addresses;
                                # 10.0.0.0/16 via vti1 (metric 100) and vti2 (metric 200)
ipsec statusall | cat           # 2 up, new outside IPs
ctr_reset; flows; ctr_show      # all 24 on whichever VTI AWS chose
```

Then fail over: with the `ping -D -O` running, `ipsec down` the tunnel that
carries the replies, wait for them to return, then `ctr_reset; flows; ctr_show`
(now the other VTI). `ipsec up` it again and check once more.

Expect: the router sends on vti1 (lower metric) whatever AWS does; replies use
the tunnel AWS picked. Measured: AWS used vti1; failover **46.0 s** after the
IKE DELETE (AWS deleted the IKE_SA within 0.1 s; the rest was the TGW route
change, with no BGP involved); after `ipsec up`, replies **stayed** on the
other tunnel (no failback), so traffic ran asymmetric and still worked.

## After step 10

Clean-up is [cleanup.md](cleanup.md). The router is destroyed with the rest,
so the `lo` addresses and counter rules don't need removing.
