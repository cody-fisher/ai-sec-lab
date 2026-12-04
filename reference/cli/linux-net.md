# Linux networking and troubleshooting

Run as root on a Linux router (Ubuntu 24.04 in Lab 2).

## Interfaces and routes

| Command | What it does |
| --- | --- |
| `ip -br addr` / `ip -br addr show type vti` | Interfaces and addresses, one line each (VTIs only). `UNKNOWN` state is normal for tunnels |
| `ip route` / `ip route show 10.0.0.0/16` | Routing table / one prefix. Two `nexthop via` lines = ECMP |
| `ip addr add 172.16.200.1/32 dev lo` / `ip addr del …` | Extra source address, e.g. to make more flows for ECMP tests |
| `sysctl net.ipv4.ip_forward` | `1` = the box routes packets |
| `ss -tulpn` (`ports` alias) | What's listening |

## iptables

| Command | What it does | Gotcha |
| --- | --- | --- |
| `iptables -I OUTPUT -d <ip> -j DROP` / `iptables -D OUTPUT -d <ip> -j DROP` | Silently cut traffic to one host (simulates a dead path) / undo | `-D` removes one copy; check nothing is left |
| `iptables -L OUTPUT -n -v --line-numbers` | Rules with packet counters and numbers; `iptables -D OUTPUT <n>` deletes by number | With `-n`, ICMP types print as numbers (`icmptype 0`) |
| `iptables -I INPUT -i vti1 -p icmp --icmp-type echo-reply` | A rule with no target only **counts**: echo replies per interface | |
| `iptables -Z INPUT` | Zero counters | Fails on Ubuntu 24.04 (iptables-nft 1.8.10, `RULE_REPLACE failed`): delete and re-add the rule instead |

## DNS and HTTP tests (any shell; Lab 4)

`dig`, `mtr`, `whois` and `ipcalc` come from the dotfiles Brewfile (`bind`,
`mtr`, `whois`, `ipcalc`); Amazon Linux has `dig` in `bind-utils`.

| Command | What it does | Gotcha |
| --- | --- | --- |
| `dig +short <name>` | Just the answers | Order rotates between queries; the set is what counts |
| `dig +short @169.254.169.253 <name>` (in a VPC) | Ask the VPC's Route 53 Resolver directly, skipping the instance's local cache | The Resolver caches for the record's TTL itself: to see weighted answers, wait longer than the TTL between queries |
| `getent ahostsv4 <name> \| awk '{print $1}' \| sort -u` | IPv4 addresses without `dig` installed | Uses the system resolver, cache included |
| `curl -s -o /dev/null -m 10 -w '%{http_code}\n' <url>` | Status code only; `000` = no answer within 10 s | Defined as `hc()` in Lab 4's `tests.md`. Check a helper's name with `type -t <name>` first: `code` and `ga` were taken |
| `curl -s -H "Host: shop.example" http://<alb>/` | Test host-based rules without DNS | Host matching is case-insensitive |
| `curl -sN <url>` | Print a streamed response as it arrives (`-N` turns off buffering) | Exit 18 = the transfer was cut with data outstanding |
| `curl -sI <url> \| grep -iE '^HTTP\|x-cache'` | Status and CloudFront cache result | `x-cache: Error from cloudfront` = CloudFront's own error, not the origin's |
| `mtr -rwc 10 <host>` (as root) or `mtr --tcp -P 443 -rwc 10 <host>` | Per-hop loss and latency (report mode) | Needs raw sockets on Linux: `sudo`, or the TCP/UDP modes |
| `ipcalc 10.40.0.0/16` | Network, broadcast, host range, size | |
| `whois <ip>` | Who owns an address block | |

## tcpdump

| Command | What it does | Gotcha |
| --- | --- | --- |
| `tcpdump -ni any -c 10 'icmp and host 10.0.1.252'` | Capture on all interfaces; each line shows the interface and `In`/`Out` | Always use `-c` and a filter. Ubuntu's AppArmor profile blocks `kill`, `pkill` and `timeout` from stopping it; `-c` makes it exit by itself |
| `tcpdump -ni vti1 -c 5 icmp &` | Background capture on one interface | Stuck one: `fg`, then Ctrl+C |
| `tcpdump -ni any -c 24 'icmp[icmptype] = icmp-echoreply'` | Replies only | |

## ping

| Command | What it does |
| --- | --- |
| `ping -D -O -i 0.2 -I <src> <dst>` | Failover timing: timestamps (`-D`), a "no answer yet" line per lost reply (`-O`), 5 per second. Gap = first reply after minus last reply before |
| `ping -c 3 -q -I <src> <dst>` | Quiet: summary only |

## Processes, logs, AppArmor

| Command | What it does |
| --- | --- |
| `pgrep -a -f 'charon\|starter'` | Matching processes with their command lines |
| `jobs`, `fg`, `kill %1` | Background jobs in this shell |
| `journalctl --since '-10min' --no-pager` / `journalctl -u <unit> -n 50` | Recent logs / one service |
| `dmesg \| grep 'apparmor="DENIED"' \| tail` | What AppArmor blocked, and which profile |
| `apparmor_parser -R /etc/apparmor.d/<profile>` | Unload a profile (until reboot); processes running under it become unconfined |
| `whoami` | Root (`#` prompt) or `ssm-user` (`$`) |
| `umask 077; nano /root/file` | Create a file only root can read (for secrets) |

Root getting "Permission denied" (not "Operation not permitted") is almost
always AppArmor, not Unix permissions.
