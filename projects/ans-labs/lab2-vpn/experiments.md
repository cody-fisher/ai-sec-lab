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
tcpdump -ni vti1 icmp &  tcpdump -ni vti2 icmp
```

Also useful: VPC console → Site-to-Site VPN → your VPN → **Tunnel details**
(status and the BGP route count per tunnel).

---

## Step 5: baseline

```bash
vtysh -c 'show ip bgp summary'          # both neighbors Established, PfxRcd >= 1
vtysh -c 'show ip route 10.0.0.0/16'    # 2 nexthops (vti1, vti2) if AWS sends equal paths
ping -c 5 -I $SRC $DST
```

TGW route table: `172.16.0.0/16`, type **propagated**, attachment = the VPN.

## Step 6: failover and ECMP

**Failover timing.** Two ways to take tunnel 1 down; they measure different things:

```bash
# A) Clean: IKE delete -> updown removes vti1 -> BGP drops at once.
ping -i 0.2 -I $SRC $DST | ts '%.s'    # second session; if ts is missing: apt-get install -y moreutils
ipsec down Tunnel1
# ...count lost replies, then:
ipsec up Tunnel1

# B) Realistic: the path just dies. Nothing tells BGP; the hold timer (30 s) decides.
TUNNEL1_OUTSIDE_IP=$(awk '/^conn Tunnel1/{f=1} f&&/right=/{sub(/.*=/,"");print;exit}' /etc/ipsec.conf)
iptables -I OUTPUT -d $TUNNEL1_OUTSIDE_IP -j DROP
# ...time the gap, then:
iptables -D OUTPUT -d $TUNNEL1_OUTSIDE_IP -j DROP
```

Expected: A is about a second; B is up to roughly the 30 s hold time (the
tunnel's own DPD may restart it later). A static VPN has no BGP; it fails over
on tunnel/DPD state instead.

**ECMP.** TGW console → Modify transit gateway → **VPN ECMP support**. ECMP
hashes flows, and one ping is one flow, so make several by pinging from extra
source addresses (all inside 172.16.0.0/16, so the cloud SG and route allow them):

```bash
for i in $(seq 1 8); do ip addr add 172.16.200.$i/32 dev lo; done
for i in $(seq 1 8); do ping -c 3 -I 172.16.200.$i $DST; done
# watch tcpdump: with ECMP on, replies arrive on both vti1 and vti2; off, only one
for i in $(seq 1 8); do ip addr del 172.16.200.$i/32 dev lo; done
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
- tcpdump: replies to `$SRC` (in 172.16.0.0/17) arrive on **vti1 only**,
  even with ECMP on. Longest prefix beats everything else.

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
# Download the new VPN's Strongswan config, then edit /root/vpn.env:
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
