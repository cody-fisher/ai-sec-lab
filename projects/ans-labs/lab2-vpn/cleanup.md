# Lab 2 clean-up checklist

Console first (Terraform doesn't know about these), then Terraform.

- [ ] VPN attachment(s) / Site-to-Site VPN connection(s) deleted (both the
      dynamic and the static one from step 10). State **deleted**.
- [ ] Customer gateway deleted (only possible once no VPN uses it).
- [ ] TGW route table: static routes removed (step 9 blackhole, step 10
      `172.16.0.0/16` → VPN).
- [ ] TGW VPC attachment to `cloud` deleted (state **deleted**, can take a
      few minutes). The `172.16.0.0/16 → TGW` route in `cloud_route_table_id`
      goes blackhole; `terraform destroy` removes the route table with it.
- [ ] Transit gateway deleted.
- [ ] Copied anything you want from the tunnel logs
      (`/ans-labs/lab2-vpn/vpn-tunnels`) into your notes; `terraform destroy`
      deletes the log group.
- [ ] `terraform destroy` (with `AWS_PROFILE=ans-lab-tf`) finished with no errors.
- [ ] Downloaded VPN config files deleted (they contain PSKs).
- [ ] `AWS_PROFILE=ans-lab ../scripts/lab-leftovers.sh` ends with "All clear"
      (it checks us-east-1, us-west-2 and global services, tagged or not).
- [ ] Cost seen noted in `notes/ans/lab2.md`.
