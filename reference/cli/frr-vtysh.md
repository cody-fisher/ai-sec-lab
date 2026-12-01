# FRR (vtysh): BGP on Linux

`vtysh` is FRR's shell. Run one command with `vtysh -c '...'`, or open `vtysh`
and type several. Inside it, `?` lists options and Tab completes. It doesn't
expand shell variables: type IPs in.

## Look

| Command | What it shows | How to read it |
| --- | --- | --- |
| `show ip bgp summary` | Each neighbor, its AS, uptime and prefixes received/sent | A **number** in State/PfxRcd = session up. A word (`Active`, `Connect`, `Idle`) = down. `PfxSnt` = prefixes you advertise to it |
| `show ip bgp neighbors <ip> advertised-routes` | What you send that neighbor, with the AS_PATH | Path `i` = your own route; prepends show as `65000 65000 i`. FRR adds your AS once more on the wire |
| `show ip bgp neighbors <ip> received-routes` | What it sent you (needs soft-reconfiguration inbound) | |
| `show ip bgp` | The whole BGP table; `=` marks multipath | |
| `show ip route bgp` | BGP routes installed in the kernel | `B>*` with two `via` lines = ECMP across both tunnels |
| `show running-config` | Current config | `write memory` saves it to `/etc/frr/frr.conf` |

From bash: `vtysh -c 'show ip bgp summary'`. Typing `show ...` straight into
bash gives "command not found" plus an apt suggestion; don't install it.

## Change (inside `vtysh`)

```text
configure terminal
ip prefix-list ONPREM-OUT seq 5 permit 172.16.0.0/16 le 24   ! /16 and anything longer up to /24
ip route 172.16.0.0/17 blackhole                              ! puts a prefix in the RIB so `network` can advertise it
route-map T2-OUT deny 10
 match ip address prefix-list SLASH17
exit
route-map T2-OUT permit 20                                    ! everything else passes
exit
route-map PREPEND permit 10
 set as-path prepend 65000 65000
exit
router bgp 65000
 address-family ipv4 unicast
  network 172.16.0.0/16
  neighbor 169.254.12.21 prefix-list ONPREM-OUT out           ! prefix-list and route-map can both apply
  neighbor 169.254.54.109 route-map PREPEND out
  maximum-paths 2                                             ! ECMP on the router side
 exit-address-family
end
clear ip bgp * soft out                                       ! re-send advertisements, sessions stay up
write memory
```

Undo any line with `no` in front of it, in the same context.

| Command | What it does |
| --- | --- |
| `clear ip bgp * soft out` | Re-advertise under new policy without dropping sessions |
| `clear ip bgp <ip>` | Hard reset one session: reconnect now |
| `write memory` | Save running config to `frr.conf` |

## Gotchas

- With `frr defaults traditional`, a neighbor in `Active`/`Connect` retries
  every **120 s**. After a tunnel comes back, `clear ip bgp <ip>` instead of
  waiting.
- eBGP passes routes learned from one neighbor to the others, so with two
  tunnels you send AWS its own prefix back (`PfxSnt 2`). AWS drops it (its ASN
  is in the path); an outbound prefix-list keeps it clean.
- The Lab 2 config sets `no bgp ebgp-requires-policy`. With that check on
  (RFC 8212), an eBGP neighbor without an in/out policy exchanges no routes,
  which looks like a session that's up but empty.
- Fast external failover is on by default: when the interface (VTI) disappears,
  the session drops at once instead of waiting for the hold timer.
