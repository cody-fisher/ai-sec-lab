# Reference

Commands I've used in these labs, organised by tool, with what each one does
and the gotchas that cost me time. Lab notes record what happened; these pages
are what to reach for next time.

Shell aliases and functions (`tfp`, `awsp`, `kcheck`, `ctr_show`…) are
documented in [dotfiles](https://github.com/cody-fisher/dotfiles): run
`dothelp` or `dothelp <topic>`.

## By tool

| Page | Covers |
| --- | --- |
| [aws-cli](cli/aws-cli.md) | Profiles and sign-in, SSM sessions, EC2/VPN describe calls, CloudFormation, tagging API, CloudWatch Logs Insights |
| [terraform](cli/terraform.md) | The plan → review → apply flow with my aliases, outputs, destroy, linting and scanning |
| [frr-vtysh](cli/frr-vtysh.md) | BGP on Linux with FRR: sessions, advertised routes, prefix-lists, route-maps, prepending |
| [strongswan](cli/strongswan.md) | IPsec tunnels with the `ipsec` command, logs, kernel SAs, AppArmor gotchas |
| [linux-net](cli/linux-net.md) | `ip`, `iptables`, `tcpdump`, `ping`, processes and AppArmor on a Linux router |
| [kubectl](cli/kubectl.md) | Inspecting and breaking a kind cluster: kubectl, plus docker/crictl inside the nodes |
| [git-gh](cli/git-gh.md) | Branch → PR → squash-merge, secret scanning, comparing branches |
| [windows-wsl](cli/windows-wsl.md) | WSL and Windows commands from the workstation setup |

## By topic

| Page | Covers |
| --- | --- |
| [ans-c01](topics/ans-c01.md) | AWS Advanced Networking Specialty: labs, notes and which tool pages they use |
| [kubernetes](topics/kubernetes.md) | Cluster lab 00 and the CKA phase |

## Format

Each tool page is a set of tables: **command · what it does · gotcha**. A
gotcha is only there if it actually bit me, and says what to do instead. Add
commands when a lab uses them; a command that isn't here yet belongs in the
page for its tool, not in a lab's notes.
