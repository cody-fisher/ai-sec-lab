# ANS-C01: AWS Certified Advanced Networking – Specialty

Exam on 2026-12-12. Labs live in [projects/ans-labs](../../projects/ans-labs/);
what I saw and the exam rules each lab confirmed are in
[notes/ans](../../notes/ans/).

| Lab | Runbook | Results and exam rules | Tools used |
| --- | --- | --- | --- |
| Setup | — | [00-setup](../../notes/ans/00-setup.md) | [aws-cli](../cli/aws-cli.md), [windows-wsl](../cli/windows-wsl.md) |
| 2: Site-to-site VPN to a TGW (BGP, then static) | [README](../../projects/ans-labs/lab2-vpn/README.md), [experiments](../../projects/ans-labs/lab2-vpn/experiments.md) | [lab2](../../notes/ans/lab2.md) | [terraform](../cli/terraform.md), [aws-cli](../cli/aws-cli.md), [strongswan](../cli/strongswan.md), [frr-vtysh](../cli/frr-vtysh.md), [linux-net](../cli/linux-net.md) |
| 3: VPC endpoints | — | — | — |
| 4: Edge (ALB, CloudFront, WAF, Global Accelerator) | — | — | — |

## Rules I've confirmed hands-on

The full lines are under "Exam rule confirmed" in each lab's notes. Short
versions, for revision:

- VPN failover takes tens of seconds (26–50 s measured), BGP or static, clean
  or silent; BFD is a Direct Connect feature, not VPN.
- TGW ECMP across tunnels/VPNs needs VPN ECMP support and equal AS_PATHs; it's
  per flow. A VGW can't ECMP across VPNs.
- Steering traffic from AWS: a longer prefix wins first, then route type
  (static > propagated), then the shortest AS_PATH.
- The TGW route table shows the attachment, never the tunnel; no automatic
  failback once a tunnel recovers.
- Static VPN: AWS picks the tunnel; only a tunnel failure moves traffic.
- TGW Amazon-side ASN: private, fixed after creation, different from the
  customer gateway's ASN.
