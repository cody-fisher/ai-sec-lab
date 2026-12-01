# Lab 2: site-to-site VPN to a Transit Gateway (BGP, then static)

A hands-on lab for the AWS Advanced Networking Specialty (ANS-C01) exam. A
simulated on-premises network connects to a VPC through a Site-to-Site VPN on a
Transit Gateway. The lab tests how AWS chooses routes on real infrastructure,
not just on paper:

- **BGP failover**: take one of the two tunnels down and measure how long traffic
  takes to move to the other.
- **ECMP**: with VPN ECMP on, the TGW spreads flows across both tunnels.
- **Steering with longer prefixes**: more-specific routes advertised on one tunnel
  pull traffic onto it.
- **Steering with AS_PATH prepending**: a longer path on one tunnel makes AWS
  prefer the other, even with ECMP on.
- **Static beats propagated**: a static TGW route overrides a BGP-propagated
  route for the same prefix.
- **Static VPN**: without BGP, AWS picks the tunnel and you can't steer it.

**Split of work:** Terraform builds only the scaffolding: two VPCs, an Ubuntu
router running strongSwan (IPsec) and FRR (BGP), and a ping target. The exam
subject (Transit Gateway, customer gateway, VPN attachment, TGW route tables) is
built by hand in the console. [experiments.md](experiments.md) has the router
commands for each test.

```text
onprem VPC 172.16.0.0/16                         cloud VPC 10.0.0.0/16
  router (Ubuntu, EIP, strongSwan+FRR, AS 65000)    t3.micro ping target 10.0.1.x
     vti1 ==== tunnel 1 ====\                    /
                             TGW (AS 64512) ---- VPC attachment
     vti2 ==== tunnel 2 ====/
```

## 1. Terraform (steps 1–2)

Terraform uses the `ans-lab-tf` profile. The provider's SDK can't read the
`aws login` credentials behind `ans-lab`, so this profile has the CLI resolve
them instead. One-time setup in `~/.aws/config`, below `[profile ans-lab]`:

```ini
[profile ans-lab-tf]
region = us-east-1
credential_process = aws configure export-credentials --profile ans-lab --format process
```

If the `admin` session has expired, run `aws login --profile admin` first.

```bash
cd projects/ans-labs/lab2-vpn
export AWS_PROFILE=ans-lab-tf
aws sts get-caller-identity      # Arn must be assumed-role/ans-lab-terraform/...
terraform init                   # commit the .terraform.lock.hcl it creates
tfcheck                          # fmt -check, validate, tflint, trivy config (offline)
terraform plan -out lab2.tfplan
../scripts/plan-summary.sh lab2.tfplan   # summary + ans-labs rule checks
terraform apply lab2.tfplan
terraform output
```

With the dotfiles shorthands, `tfp` plans to `plan.tfplan` and prints the
summary. It refuses to run unless `tfwho` shows `ans-lab-terraform`: the
expected role is in `../.tf-expect-role`. `tfa` applies that same plan file.
Run `tflint --init` once to download the AWS plugin pinned in `../.tflint.hcl`.

Wait about 3 minutes for the router bootstrap (apt installs strongSwan and FRR).
Ready when `/root/bootstrap-done` exists.

## 2. Outputs the console steps need

| Console step | Output |
| --- | --- |
| TGW VPC attachment: VPC, subnet | `cloud_vpc_id`, `cloud_subnet_id` |
| Route `172.16.0.0/16` → TGW | `cloud_route_table_id` |
| Customer gateway: IP address (BGP ASN 65000) | `router_eip` |
| VPN: Tunnel 1 and 2 activity log group | `vpn_tunnel_log_group` |
| Session Manager to the router | `router_instance_id` |
| Ping target | `cloud_instance_private_ip` |

## 3. Console (step 3, you)

In this order, us-east-1. Tag every resource `Project=ans-labs`, `Lab=lab2-vpn`,
`Owner=cody`, `DeleteBy=same-day`, `ManagedBy=console` (the console suggests
the first four from the Terraform resources).

| Resource | Name | Settings |
| --- | --- | --- |
| Transit gateway | `lab2-tgw` | Amazon side ASN 64512 (private, fixed after create, ≠ CGW ASN); DNS support on; **VPN ECMP support off** (turned on in step 6); default route table association + propagation on; the rest off/blank. Description: what it connects |
| TGW default route table (auto-created) | `lab2-tgw-rt-default` | Tag it once the TGW is Available; every step reads this table |
| VPC attachment | `lab2-tgw-attach-cloud` | VPC `cloud_vpc_id`, subnet `cloud_subnet_id` only, appliance mode off |
| Route in `cloud_route_table_id` | (none) | `172.16.0.0/16` → the TGW (once the attachment is Available) |
| Customer gateway | `lab2-cgw-onprem-router` | BGP ASN 65000, IP `router_eip`, no certificate; Device: `strongSwan + FRR on lab2-onprem-router` |
| VPN connection | `lab2-vpn-bgp` | Target Transit gateway; routing **Dynamic**; PSK storage Standard; tunnel bandwidth Standard; acceleration off; CIDRs, outside IP type and tunnel options default; **per tunnel: activity log + BGP log on, json, `vpn_tunnel_log_group`** (set now: changing tunnel options later restarts the tunnel) |
| VPN's TGW attachment (auto-created) | `lab2-tgw-attach-vpn-bgp` | Tag it while the VPN is pending |

Step 10 repeats the VPN with routing **Static** (`lab2-vpn-static`,
`lab2-tgw-attach-vpn-static`, BGP log off) and a TGW static route instead of
propagation; see [experiments.md](experiments.md).

Wait for the VPN to show *Available* (5–10 minutes). Its tunnels stay *Down*
until the router is configured.

Download the config: VPN → **Download configuration** → vendor *Generic*,
platform *Generic*, software *Vendor agnostic*, IKE version *ikev2* (the
Strongswan entry isn't always offered, and only six values are copied by hand
anyway). Save it outside the repo (or name it `*vpn-config*` so the parent
.gitignore matches it). It contains the PSKs.

Where the `vpn.env` values are, in each *IPSec Tunnel #n* block:

| `vpn.env` | Generic config |
| --- | --- |
| `TUNNELn_PSK` | #1 Internet Key Exchange → Pre-Shared Key |
| `TUNNELn_OUTSIDE_IP` | #3 Tunnel Interface → Outside IP → Virtual Private Gateway |
| `TUNNELn_INSIDE_CIDR` | #3 Tunnel Interface → Inside IP → Virtual Private Gateway (with /30) |
| `AWS_ASN` | #4 BGP → Virtual Private Gateway ASN |

Optional tightening: set `ike_peer_cidrs = ["<t1 outside ip>/32", "<t2 outside ip>/32"]`
in a `terraform.tfvars` and apply again. That narrows the router's UDP 500/4500 ingress.

## 4. Router (step 4)

```bash
AWS_PROFILE=ans-lab aws ssm start-session --target "$(terraform output -raw router_instance_id)"   # needs session-manager-plugin
sudo -i
test -f /root/bootstrap-done && echo ready
umask 077; nano /root/vpn.env      # paste vpn.env.example, fill in from the downloaded config
/root/render-router.sh
```

The script ends with `ipsec status`, the VTIs, `show ip bgp summary` and the
`T1_AWS`/`T2_AWS`/`SRC` values experiments.md uses. Then go to
[experiments.md](experiments.md) step 5.

Changed `render-router.sh` in the repo after apply? user_data changes are
ignored on purpose, so paste the new version over SSM, or run
`terraform apply -replace=aws_instance.router` (new router = new EIP: the
customer gateway and VPN must be rebuilt).

## Troubleshooting

Routers built after 2026-12-01 have Ubuntu's AppArmor profiles for charon,
stroke and tcpdump disabled at bootstrap (lab only, see
`router/user-data.yaml.tftpl`), which removes the AppArmor items below. They
stay here for a router built from an older copy.

- **Tunnels not INSTALLED**: `journalctl -u strongswan-starter -n 50`. Common
  causes: PSK typo, wrong outside IP, the proposals don't match (the tunnel
  options must allow AES128/SHA2-256/DH14; the AWS defaults do).
- **Tunnels up, vti1/vti2 missing**: the updown hook didn't run. Check
  `journalctl -t lab2-updown` and `dmesg | grep DENIED`. If AppArmor blocked
  it: `aa-complain /usr/lib/ipsec/charon` (lab box only), then
  `systemctl restart strongswan-starter`.
- **`systemctl is-active strongswan-starter` says inactive, tunnels up**:
  strongSwan was started with `ipsec restart`/`ipsec start` (outside systemd;
  routers built before this fix). Harmless; `ipsec status` still works.
- **VTIs up, BGP not Established**: `ping $T1_AWS` over the VTI; check AWS_ASN
  matches the TGW's Amazon side ASN.
- **BGP up, ping fails**: missing `172.16.0.0/16 → TGW` route in the cloud
  route table, or pinging without `-I $SRC`.
- **`ipsec up`/`down`/`status` print nothing**: Ubuntu's AppArmor profile for
  `stroke` (behind every `ipsec` command) denies writing to the SSM terminal
  (`dmesg`: `profile="/usr/lib/ipsec/stroke" … name="/dev/pts/N"`). The
  command still runs. Pipe it: `ipsec status | cat`, `ipsec up Tunnel1 | cat`.
  After a silent failure (step 6b) AWS may take a minute or two to accept the
  new IKE_SA.
- **"charon is already running … skipping daemon start"** after re-running an
  older `render-router.sh` (it used `ipsec restart`): the old charon outlived
  the restart and kept the old tunnels. `ipsec stop | cat`, kill the leftover
  charon, `rm -f /var/run/charon.pid /var/run/starter.charon.pid`, re-run.
- **Tunnel ESTABLISHED/INSTALLED but BGP `Active`/`Connect`**: FRR's
  traditional defaults retry every 120 s. `vtysh -c 'clear ip bgp <T_AWS>'`
  connects now.
- **Can't stop tcpdump** (`Permission denied`, even as root): Ubuntu's AppArmor
  profile for tcpdump blocks signals from your shell. `fg` then Ctrl+C, or
  `apparmor_parser -R /etc/apparmor.d/usr.bin.tcpdump && pkill tcpdump`.
  Avoid it with `tcpdump -c N` (`timeout` is blocked too).
- **Commands from a pasted vtysh line fail in bash** ("show: command not
  found"): `show ...` is FRR syntax. Use `vtysh -c 'show ip bgp summary'` or
  open `vtysh` first.

## Cost (us-east-1, approx.)

TGW VPC attachment $0.05/h + VPN attachment $0.05/h + VPN connection $0.05/h +
t3.small $0.021/h + t3.micro $0.010/h + public IPv4 $0.005/h ≈ **$0.19/h**,
plus TGW data processing ($0.02/GB, negligible here). Step 10 with two VPNs
briefly: +$0.10/h. A full day left running is ~$4.50, close to the
$5 budget, so clean up the same day.

## Clean-up

[cleanup.md](cleanup.md). Order: VPN attachment(s) → customer gateway → TGW
route table static routes → TGW VPC attachment → TGW → `terraform destroy`.
