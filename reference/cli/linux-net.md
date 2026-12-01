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
