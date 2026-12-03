# Lab 2: site-to-site VPN with BGP to a Transit Gateway (and static)

Region: us-east-1 · Times in UTC (the router's clock)

- Session 1: 2026-11-29, `tfa` ≈ 21:35, in step 3 (TGW) ≈ 01:00 on 11-30, ended
  early ≈ 01:15 (estimate); everything torn down (`lab-leftovers.sh` clean the
  next day).
- Session 2: 2026-11-30, `tfa` ≈ 19:38, VPN created ≈ 20:57, router up 21:43,
  break 22:15 to 01:00 (2026-12-01) with everything left running, step 5 at
  01:26, 6a at 01:40, 6b at 02:16, step 10 failover 04:04, destroyed ≈ 04:25

## What I built

- `cloud` VPC 10.0.0.0/16 (`lab2-cloud`), ping target `lab2-cloud-target`
  10.0.1.252, t3.micro AL2023 (Terraform)
- `onprem` VPC 172.16.0.0/16 (`lab2-onprem`), router `lab2-onprem-router`
  172.16.1.179, t3.small Ubuntu 24.04, EIP 52.1.18.209 (Terraform)
- Log group `/ans-labs/lab2-vpn/vpn-tunnels`, 1-day retention, for tunnel
  activity + BGP logs (Terraform)
- TGW `lab2-tgw` `tgw-0e2505e82b4cb41a5`, Amazon side ASN 64512, ECMP at create:
  off (console)
- TGW default route table named `lab2-tgw-rt-default`
  `tgw-rtb-06528006ab1464c83` (console, auto-created)
- VPC attachment `lab2-tgw-attach-cloud` `tgw-attach-0c902747730b6698a` →
  `cloud`; route 172.16.0.0/16 → TGW in `lab2-cloud-private` (console)
- Customer gateway `lab2-cgw-onprem-router` `cgw-0ff83b799f6c0e73d` (ASN 65000,
  52.1.18.209) (console)
- VPN `lab2-vpn-bgp` `vpn-0c270c5abc5228a56` dynamic, VPN attachment
  `lab2-tgw-attach-vpn-bgp` `tgw-attach-0ac55aac11848c8ea`; later
  `lab2-vpn-static` `vpn-09f2e0c6ace3ed5e9` static, VPN attachment
  `lab2-tgw-attach-vpn-static` `tgw-attach-08ac0ad879577fa09` (console)
- BGP VPN tunnel 1: outside 35.174.152.148, inside 169.254.12.20/30 (AWS .21, me
  .22, vti1)
- BGP VPN tunnel 2: outside 100.60.67.81, inside 169.254.54.108/30 (AWS .109, me
  .110, vti2)
- Static VPN tunnel 1: outside 35.170.222.118, inside 169.254.225.12/30 (AWS
  .13, me .14, vti1)
- Static VPN tunnel 2: outside 52.22.42.120, inside 169.254.30.32/30 (AWS .33,
  me .34, vti2)
- Router: strongSwan (route-based, VTIs) + FRR, AS 65000, outbound prefix-list
  `ONPREM-OUT` (172.16.0.0/16 le 24)
- All console resources tagged Project=ans-labs, Lab=lab2-vpn, Owner=cody,
  DeleteBy=same-day, ManagedBy=console

## Console fields I had to fill in

Each field, what I set, and what it does or why it matters.

| Wizard | Field | My value | What it does / why it matters |
| --- | --- | --- | --- |
| Transit gateway | Amazon side ASN | 64512 (default) | Must be private (64512–65534 or 4200000000–4294967294), can't change after create, must differ from the CGW ASN. |
| Transit gateway | DNS support | Enable | Allows instances in attached VPCs to resolve public IPv4 DNS hostnames to private IPv4 addresses across VPCs |
| Transit gateway | Security group referencing support | Off | Lets SG rules in one attached VPC reference SGs in another; not needed here. |
| Transit gateway | VPN ECMP support | Off (on in step 6c) | Lets the TGW spread flows across tunnels/VPNs with equal BGP paths. Off: TGW uses one tunnel. Can be changed later. |
| Transit gateway | Default route table association | On | New attachments are associated with the default TGW route table automatically. |
| Transit gateway | Default route table propagation | On | Attachments propagate their routes (VPC CIDR, BGP-learned VPN routes) into the default table automatically. |
| Transit gateway | Auto accept shared attachments | Off | Only matters for attachments from other accounts (RAM sharing). |
| Transit gateway | Multicast support | Off | Only for multicast domains. |
| Transit gateway | Transit gateway CIDR blocks | Blank | Only needed for Connect (GRE) peers. |
| TGW attachment | Attachment type | VPC | VPC, VPN, peering, Connect or Direct Connect gateway. The VPN attachment is created by the VPN wizard, not here. |
| TGW attachment | Subnet IDs (one per AZ) | `lab2-cloud-private` only | The TGW puts an ENI in each chosen subnet; it can only reach AZs that have one. |
| TGW attachment | Appliance mode support | Off | Keeps both directions of a flow in one AZ; needed for stateful appliances (firewalls) in the VPC. |
| Customer gateway | BGP ASN | 65000 | My side's ASN; private, different from 64512 (eBGP). |
| Customer gateway | IP address | 52.1.18.209 (router EIP) | The public IP AWS builds the tunnels to. New EIP = new customer gateway. |
| Customer gateway | Certificate ARN / device | None / `strongSwan + FRR on lab2-onprem-router (Ubuntu 24.04)` | Certificate auth is the alternative to PSKs (needs AWS Private CA). Device is just a label. |
| VPN | Target gateway type | Transit gateway | TGW or VGW. Only the TGW supports ECMP across VPNs and accelerated VPN. |
| VPN | Routing options (dynamic/static) | Dynamic (BGP) | BGP: routes propagate and failover follows BGP. Static comes in step 10. |
| VPN | Local / remote IPv4 network CIDR | 0.0.0.0/0 (default) | The traffic selectors. Route-based tunnels use any-to-any; routing decides what goes where. |
| VPN | Outside IP address type | Public IPv4 | Private IPv4 is for VPN over Direct Connect. |
| VPN | Tunnel inside CIDR / PSK (left blank) | AWS generated | AWS picks a /30 from 169.254.0.0/16 and a PSK per tunnel. |
| VPN | Pre-shared key storage | Standard | Secrets Manager is the production option: access control, audit, rotation (about $0.40 per secret per month). |
| VPN | Tunnel bandwidth | Standard | Up to 1.25 Gbps per tunnel. Large (5 Gbps) is TGW/Cloud WAN only and costs more. |
| VPN | Enable acceleration | Off | Global Accelerator edge path; TGW only, can't change after create, extra cost. |
| VPN | Tunnel activity log / BGP log | On, json, `/ans-labs/lab2-vpn/vpn-tunnels` | AWS's side of IKE/IPsec/DPD and BGP. Turn on at create: changing tunnel options later restarts the tunnel. |
| VPN | Tunnel options I didn't change (IKE versions, DH groups, DPD, startup action) | Defaults | Defaults allow IKEv2 + AES128/SHA2-256/DH14, which the router uses. Startup action "add": the customer side starts IKE. |
| VPN download | Vendor / platform / IKE version | Generic / Generic / Vendor agnostic / ikev2 | Strongswan wasn't listed; only 6 values are copied by hand, so any vendor works. |

## Break-it results

| Step | What I did | What I expected | What I saw (TGW route table / tcpdump vti1, vti2) | Matches? |
| --- | --- | --- | --- | --- |
| 5 baseline | BGP up, ping cloud | 172.16.0.0/16 propagated from VPN | BGP Established on both tunnels; 5/5, ~1.6 ms; requests and replies both on vti1 (tunnel 1); TGW route table shows 172.16.0.0/16 propagated from the VPN attachment | ✅ |
| 6a failover, clean | `ipsec down Tunnel1` | ~1 s failover | Lost 240 pings = **50.1 s** (01:40:45.5 → 01:41:35.6). AWS logged the IKE DELETE at 01:40:45 but kept BGP until hold-timer expiry (01:41:15, +29.6 s), then ~20 s of TGW convergence → tunnel 2 (RTT 1.7 → 2.1 ms). Router side switched at once. | ❌ expected ~1 s; my assumption was wrong |
| 6b failover, path dies | `iptables` drop to the **active** tunnel (tunnel 2; first try on tunnel 1 lost nothing, see Surprises) | ≤ 30 s (BGP hold timer) | Lost 124 pings ≈ **26 s** (≈ 02:16:26 → 02:16:52), failed over to tunnel 1 (RTT ~1.8 ms). Faster than the clean case. Cause not confirmed: the 6b tunnel logs weren't saved before `terraform destroy` removed the log group. | ✅ |
| 6c ECMP off → on | 8 sources (172.16.200.1–8 on `lo`) × 3 pings, reply counters per VTI (iptables count rules) | off: one VTI · on: both | ECMP off: **24/24 on vti1** (tunnel 1, where 6b left it) · ECMP on: **vti1 9, vti2 15** = 3 flows on tunnel 1, 5 on tunnel 2. Each source stayed on one tunnel (per-flow hash). TGW route table looks the same either way. | ✅ |
| 7 longer prefixes | /17s on tunnel 1 only | replies only on vti1 | Advertised: tunnel 1 = /16 + both /17s (3), tunnel 2 = /16 only (route-map T2-OUT). TGW table: /16 + two /17s propagated · counters vti1 24, vti2 0, ECMP on. After removing the /17s: split again (vti1 15, vti2 9). | ✅ |
| 8 AS_PATH prepend | prepend on tunnel 2 (route-map PREPEND: `65000 65000`) | only vti1, even with ECMP | Advertised: tunnel 1 `i` (AWS sees 65000), tunnel 2 `65000 65000 i` (AWS sees 65000 ×3). TGW table unchanged: one /16 → VPN attachment. Counters vti1 24, vti2 0, ECMP on. | ✅ |
| 9 static blackhole | static /16 → blackhole | ping fails, propagated route still listed | Counters vti1 0, vti2 0; ping 3/3 lost; BGP still Established on both (PfxRcd 1, PfxSnt 1). Propagated /16 **not** listed: the console shows only the winning route per prefix (type Static, state Blackhole); Tunnel details still showed 1 BGP route per tunnel. After deleting it: first run 21/24 (one flow lost while the propagated route came back), next run 24/24 (vti1 18, vti2 6). | ✅ ping/BGP · ❌ "still listed" |
| 10 static VPN | new static VPN, both tunnels up | AWS picks the tunnel; I can't | Router: 10.0.0.0/16 via vti1 metric 100, vti2 metric 200, FRR off. AWS used **vti1** (24/24). After `ipsec down Tunnel1` → **vti2** (gap not captured). Re-run with `ipsec down Tunnel2` (replies' tunnel): lost 220 = **46.0 s** (04:03:55.9 → 04:04:41.9), back on vti1; first replies had TTL 121/123 before settling at 125 (extra hops while the TGW converged). Tunnel 2 IKE log: "AWS tunnel is deleting IKE_SA" at 04:03:55.935 (+0.1 s), so AWS knew at once; the 46 s is AWS turning "tunnel down" into a TGW route change, with no BGP involved. After `ipsec up Tunnel1`: router sends on vti1 again, replies **stayed on vti2** (no failback; asymmetric but works). | ✅ |

Surprises and things that broke (with the fix):

- Strongswan vendor not in the download list → used Generic / Vendor agnostic;
  only 6 values are copied by hand anyway.
- Router sent AWS's own 10.0.0.0/16 back to it (PfxSnt 2; AWS drops it, its ASN
  is in the AS_PATH) → outbound prefix-list ONPREM-OUT.
- `systemctl is-active strongswan-starter` = inactive with tunnels up →
  `ipsec restart` starts strongSwan outside systemd; script now uses systemctl.
- Couldn't stop tcpdump, even as root ("Permission denied") → Ubuntu's AppArmor
  profile blocks signals; use `tcpdump -c N`.
- `show ip bgp summary` typed in bash → it's FRR syntax: `vtysh -c '...'`.
- `aws login` session expired overnight → `aws login --profile admin`.
- Session Manager plugin missing in WSL → installed AWS's .deb (now in the
  dotfiles restore steps).
- No log group existed for the tunnel logs → added `aws_cloudwatch_log_group` to
  the Terraform (scaffolding, not an exam console step), so `terraform destroy`
  removes it.
- 6b first try (drop tunnel 1): no loss at all. After 6a the traffic had stayed
  on tunnel 2 (the TGW doesn't fail back with ECMP off, and the router's hash
  also picked vti2) → find the active tunnel with `tcpdump -ni any icmp` first,
  then break that one.
- After 6b, tunnel 2 looked down: ipsec up prints nothing on this box (found
  later: AppArmor's stroke profile blocks writing to the SSM terminal;
  `ipsec ... | cat` shows it), IPsec actually came back at 02:23:10, but BGP sat
  in Active (FRR retries every 120 s) → clear ip bgp; check statusall and the
  journal, not the up output.
- iptables -Z fails on Ubuntu 24.04 (RULE_REPLACE failed, iptables-nft 1.8.10) →
  reset counters by deleting and re-adding the rules.
- Step 10 re-render: "charon is already running … skipping daemon start", no
  tunnels. The old charon (from 21:43) survived `ipsec restart`, and root
  couldn't kill it ("Permission denied": AppArmor's charon profile blocks
  signals) → `apparmor_parser -R /etc/apparmor.d/usr.lib.ipsec.charon` (lab
  only), kill, remove the PID files, re-run.
- `lab-leftovers.sh` after clean-up listed deleted resources: the tagging API
  (`resourcegroupstaggingapi get-resources`) doesn't filter by state and lags up
  to ~1 h → script now exits 3 for a tag-only hit instead of "leftovers found".

## Exam rule confirmed

One line each, with the practice question number where one applies.

- Two tunnels per VPN: AWS Site‑to‑Site VPN uses two tunnels to provide high
  availability and automatic failover, with each tunnel placed in a different
  AWS Availability Zone. This ensures that if one tunnel goes down due to
  maintenance or failure, traffic seamlessly shifts to the other tunnel for
  uninterrupted connectivity. (Not seamless in practice: 26–50 s of loss in my
  tests, and only if the CGW has both tunnels configured.)
- BGP vs static failover: VPN failover time is set by AWS's side: BGP hold timer
  30 s plus TGW convergence (~50 s total in my test), even when the customer
  gateway shuts the tunnel down cleanly. BFD isn't available on Site-to-Site VPN
  (it is on Direct Connect), so there's no sub-second failover. (my numbers: BGP
  50.1 s clean / ≈ 26 s silent drop, static 46.0 s clean). Static isn't faster:
  even without BGP, AWS took ~46 s to move the replies after an IKE DELETE.
- No failback: with ECMP off the TGW stays on the tunnel it failed over to, even
  after the other tunnel and its BGP session are back.
- ECMP: VGW can't ECMP across VPNs (one active tunnel); TGW spreads flows across
  tunnels/VPNs (needs VPN ECMP support + equal AS_PATH). Per flow, not per
  packet: 8 flows split 3/5 in my test. It's how to go past 1.25 Gbps per tunnel
  over VPN.
- Steering with longer prefixes: Steering inbound traffic (AWS → on-prem) onto
  one tunnel or connection: advertise more specific prefixes on the preferred
  path. Longest prefix match wins over ECMP and over AS_PATH. Q40 / Q23
- Steering with AS_PATH: prepend on the backup path so AWS prefers the other one
  for the same prefix; a longer AS_PATH also isn't "equal", so ECMP stops (24/24
  on tunnel 1 with ECMP on). Weaker than a longer prefix, which wins before
  AS_PATH is compared.
- TGW route priority, same prefix: static > prefix-list reference > VPC
  propagated > DX gateway propagated > Connect > VPN; among VPN BGP routes,
  shortest AS_PATH. Longest prefix always first.
- The TGW route table shows the VPN *attachment* as the target, never a tunnel.
  Tunnel choice (ECMP, AS_PATH) is only visible from the customer side
  (tcpdump/counters).
- Static vs propagated (same prefix): static wins, even a blackhole; the TGW
  drops the traffic while BGP stays up and the propagated route is hidden, not
  gone. Blackhole static = block a CIDR without touching BGP. Q10
- Static VPN tunnel choice: AWS picks the active tunnel; the customer side can't
  steer it (no prefixes or AS_PATH). Failover follows tunnel status (IKE/DPD),
  and AWS doesn't fail back when the other tunnel returns. Need control → BGP.
  Q45
- AS_PATH loop prevention: AWS drops a route that already has 64512 in its path
  (seen when my router echoed 10.0.0.0/16 back). Same reason sites sharing one
  ASN need different ASNs or `allowas-in`.
- One flow = one tunnel: with two equal paths the router still sent every packet
  of one ping on vti1 (per-flow hash). ECMP needs many flows to show.
- Tunnel won't come up → VPN tunnel activity logs (CloudWatch Logs), not VPC
  Flow Logs (they can't see IKE).

## Cost seen

- Budget lab-monthly-5usd: $5/month, credits excluded, alerts at 50%/100%
  actual + 100% forecast.
- Session 1: ≈ 3.7 h (21:35 to ≈ 01:15) × ~$0.19/h ≈ $0.70 at most; the TGW and
  VPN existed only for the last part, so probably less (estimate from README)
- Session 2: 19:38 to ≈ 04:25 = ≈ 8.8 h × ~$0.19/h ≈ $1.65 (a second VPN +
  attachment overlapped briefly in step 10), including ≈ 2.75 h left running
  during a break (≈ $0.50; cheaper than rebuilding). Before midnight UTC ≈ 4.4 h
  ≈ $0.85 counts toward November.
- Month boundary: the budget resets at 00:00 UTC on the 1st, so session 2's
  hours after that count toward December.
- Cost Explorer next day (service breakdown: VPC/TGW, VPN, EC2, public IPv4): $…
- Budget alerts triggered: none / …
- `lab-leftovers.sh` at ≈ 04:27: every per-type check clean; only the tagging
  API still listed the just-deleted resources (it lags up to ~1 h). Re-run at
  …:… → all clear: yes / no
