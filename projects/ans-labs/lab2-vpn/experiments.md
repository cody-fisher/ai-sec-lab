# Lab 2 experiments (steps 5–10)

Run on the router in an SSM session as root (`sudo -i`). `render-router.sh`
prints the values used below at the end:

```bash
T1_AWS=169.254.x.1   # tunnel 1 BGP neighbor (vti1)
T2_AWS=169.254.y.1   # tunnel 2 BGP neighbor (vti2)
SRC=172.16.1.x       # router private IP
DST=10.0.1.x         # terraform output cloud_instance_private_ip
```

In `vtysh`, type the IPs in yourself; it doesn't expand shell variables.
To undo everything and get back to the baseline, re-run `/root/render-router.sh`.

How to tell which tunnel AWS uses: the **TGW route table only shows the VPN
attachment, not the tunnel**. The tunnel shows on the router: echo *replies*
come back from AWS, so watch them per VTI in a second SSM session:

```bash
tcpdump -ni vti1 -c 5 icmp &  tcpdump -ni vti2 -c 5 icmp &
ping -c 5 -I $SRC $DST
```

Always give tcpdump `-c` (and an `icmp` filter: BGP keepalives never stop).
Ubuntu's AppArmor profile for tcpdump blocks `kill`, `pkill` and `timeout`,
even as root; `-c` makes it exit by itself. Stuck with one anyway: `fg` then
Ctrl+C, or `apparmor_parser -R /etc/apparmor.d/usr.bin.tcpdump && pkill tcpdump`.

Also useful: VPC console → Site-to-Site VPN → your VPN → **Tunnel details**
(status and the BGP route count per tunnel).

---

## Step 5: baseline

```bash
vtysh -c 'show ip bgp summary'          # both neighbors Established, PfxRcd >= 1, PfxSnt 1
vtysh -c "show ip bgp neighbors $T1_AWS advertised-routes"   # only 172.16.0.0/16 (ONPREM-OUT)
vtysh -c 'show ip route 10.0.0.0/16'    # 2 nexthops (vti1, vti2) if AWS sends equal paths
ping -c 5 -I $SRC $DST
```

TGW route table: `172.16.0.0/16`, type **propagated**, attachment = the VPN.

## Step 6: failover and ECMP

**Failover timing.** Two ways to take tunnel 1 down; they measure different things:

```bash
# A) Clean: IKE delete -> updown removes vti1 -> BGP drops at once.
ping -D -O -i 0.2 -I $SRC $DST    # second session; -D = timestamps, -O = prints "no answer yet" for each lost reply
ipsec down Tunnel1
# ...count lost replies, then:
ipsec up Tunnel1

# B) Realistic: the path just dies. Nothing tells BGP; the hold timer (30 s) decides.
TUNNEL1_OUTSIDE_IP=$(awk '/^conn Tunnel1/{f=1} f&&/right=/{sub(/.*=/,"");print;exit}' /etc/ipsec.conf)
iptables -I OUTPUT -d $TUNNEL1_OUTSIDE_IP -j DROP
# ...time the gap, then:
iptables -D OUTPUT -d $TUNNEL1_OUTSIDE_IP -j DROP
```

Expected: the router side switches at once in both cases, but the return path
waits for AWS. Measured in A (2026-12-01): AWS logged the IKE DELETE at once yet
kept the BGP session until its 30 s hold timer expired, then the TGW took ~20 s
more to move to tunnel 2: **~50 s total**. B should be similar or a bit longer.
The tunnel logs (`/ans-labs/lab2-vpn/vpn-tunnels`, IKE and BGP streams per
tunnel) show each stage. A static VPN has no BGP; it fails over on tunnel/DPD
state instead.

**ECMP.** TGW console → Modify transit gateway → **VPN ECMP support**. ECMP
hashes flows, and one ping is one flow, so make several by pinging from extra
source addresses (all inside 172.16.0.0/16, so the cloud SG and route allow them):

Count echo replies per VTI with iptables rules that have no target (they only
count). `iptables -Z` fails on Ubuntu 24.04 (iptables-nft 1.8.10,
`RULE_REPLACE failed`), so reset by re-creating the rules:

```bash
ctr_reset() { for v in vti1 vti2; do
  iptables -D INPUT -i $v -p icmp --icmp-type echo-reply 2>/dev/null
  iptables -I INPUT -i $v -p icmp --icmp-type echo-reply; done; }
ctr_show() { iptables -L INPUT -n -v | grep vti; }   # -n prints "icmptype 0", so grep vti
flows() { for i in $(seq 1 8); do ping -c 3 -q -I 172.16.200.$i $DST >/dev/null; done; }

for i in $(seq 1 8); do ip addr add 172.16.200.$i/32 dev lo; done
ctr_reset; flows; ctr_show
# ECMP off: 24 on one VTI. ECMP on: split in multiples of 3 (measured: 9 / 15)
```

Keep the addresses and counters for steps 7–8. Clean up after step 8:

```bash
for i in $(seq 1 8); do ip addr del 172.16.200.$i/32 dev lo; done
for v in vti1 vti2; do iptables -D INPUT -i $v -p icmp --icmp-type echo-reply; done
```

## Step 7: longer prefixes (tunnel 1 only)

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
clear bgp ipv4 unicast <T2_AWS> soft out
show ip bgp neighbors <T1_AWS> advertised-routes
show ip bgp neighbors <T2_AWS> advertised-routes
```

Look for:

- advertised-routes: T1 has /16 + both /17s; T2 has only the /16.
- TGW route table: the two /17s appear (propagated) next to the /16.
- Counters (`ctr_reset; flows; ctr_show`): all 24 replies on **vti1 only**,
  even with ECMP on. The 8 sources (172.16.200.x) fall in 172.16.128.0/17, so
  they test the second /17. Longest prefix beats everything else.

Remove:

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
clear bgp ipv4 unicast * soft out
```

Check the /17s are gone from the TGW route table before step 8.

## Step 8: AS_PATH prepend on tunnel 2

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
clear bgp * soft out
show ip bgp neighbors <T2_AWS> advertised-routes    # Path: 65000 65000 65000
```

Look for: ECMP still on, run the multi-source ping loop from step 6 again;
replies arrive on **vti1 only**. ECMP only spreads over equal-cost paths, and a
longer AS_PATH isn't equal. The TGW route table looks the same as before (one
/16, VPN attachment), which is why tcpdump is the proof.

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
clear bgp * soft out
```

## Step 9: static beats propagated (console only)

1. TGW route table → Create static route: `172.16.0.0/16`, **Blackhole**.
2. Route table now shows the static blackhole as active for the /16. The
   propagated /16 from the VPN is no longer used for that prefix.
3. `ping -I $SRC $DST` fails, although BGP is still Established and the
   VPN still propagates the route.
4. Delete the static route; ping works again.

Note: this applies to the **same** prefix. A propagated *longer* prefix would
still win over a static /16 (longest prefix is checked first).

## Step 10: static VPN, AWS picks the tunnel

Console: create a **new** VPN attachment on the TGW, same customer gateway,
routing **Static** (you can't change an existing VPN's routing type). Delete
the dynamic one once the new one exists to stop paying for both. TGW route
table: static route `172.16.0.0/16` → the new VPN attachment.

Router:

```bash
# Download the new VPN's config (Generic, IKEv2), then edit /root/vpn.env:
#   VPN_MODE=static, new TUNNEL1_/TUNNEL2_ outside IPs, PSKs, inside CIDRs
/root/render-router.sh          # stops FRR, builds vti1/vti2,
                                # 10.0.0.0/16 via vti1 (metric 100) and vti2 (metric 200)
ip route show 10.0.0.0/16
ping -I $SRC $DST               # with tcpdump on both VTIs
```

Look for: the router *sends* on vti1 (lower metric), but replies come back on
whichever tunnel **AWS** chose. It can be vti2, and you can't influence it (no
BGP, so no prefixes and no AS_PATH). Force it: `ipsec down Tunnel1` or
`Tunnel2` (whichever carries replies) and watch them move to the other tunnel.
`ipsec up` it again afterwards.
