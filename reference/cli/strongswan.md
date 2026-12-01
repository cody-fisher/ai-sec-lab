# strongSwan (`ipsec`): IPsec tunnels

The classic `ipsec`/stroke interface (`/etc/ipsec.conf`, `/etc/ipsec.secrets`)
as used on the Lab 2 router: route-based tunnels with one VTI each.

## Commands

| Command | What it does | Gotcha |
| --- | --- | --- |
| `ipsec statusall \| cat` | Daemon, loaded connections and every security association (SA) with traffic counters | On Ubuntu, AppArmor can stop `ipsec` writing to an SSM terminal: no output at all. Piping through `cat` always works |
| `ipsec status \| cat` | Short version: SAs only | |
| `ipsec up Tunnel1 \| cat` | Start one connection | Returns before the tunnel is up; confirm with `statusall`. After a silent failure the far end may refuse for a minute or two |
| `ipsec down Tunnel1 \| cat` | Clean shutdown: sends an IKE DELETE | The far end learns at once; routing may still take tens of seconds |
| `systemctl restart strongswan-starter` | Restart through systemd | Prefer to `ipsec restart`, which starts the daemons outside systemd (`systemctl is-active` then says inactive) and can race the old charon |
| `journalctl --since '-10min' \| grep charon` | charon's log: negotiation, retransmits, errors, DPD | Where to look when `ipsec up` says nothing |
| `ip xfrm state` | SAs in the kernel (`grep -c '^src'`: 2 per tunnel) | Independent of the `ipsec` command |
| `ls -l /var/run/charon.ctl` | The stroke control socket exists | `charon.vici` instead = the newer swanctl setup |

## Reading `statusall`

- `ESTABLISHED` = IKE SA up; `INSTALLED, TUNNEL` = the child (ESP) SA up.
  `ESP in UDP` = NAT-T (port 4500).
- `0.0.0.0/0 === 0.0.0.0/0` = route-based: the VTI and the routing table
  decide what goes in the tunnel, not the IPsec policy.
- `bytes_i / bytes_o (N pkts, Xs ago)` = traffic; `0 bytes` = idle tunnel.

## AppArmor on Ubuntu 24.04

The packaged profiles for `charon` and `stroke` caused three problems on a
root shell over SSM:

| Symptom | Cause | Fix (lab router only) |
| --- | --- | --- |
| `ipsec status/up/down` print nothing | stroke may not write to `/dev/pts/N` | `\| cat`, or remove the profile |
| `kill <charon pid>`: Permission denied, even as root | The charon profile blocks signals | `apparmor_parser -R /etc/apparmor.d/usr.lib.ipsec.charon`, then kill |
| "charon is already running … skipping daemon start" | `ipsec restart` couldn't stop the old charon, so it kept the old config | Stop it as above, `rm -f /var/run/charon.pid /var/run/starter.charon.pid`, start again |

`dmesg | grep 'apparmor="DENIED"'` shows which profile is blocking. The Lab 2
bootstrap now disables these profiles on its throwaway router.
