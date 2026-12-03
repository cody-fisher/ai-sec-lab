# Lab 3 clean-up checklist

Console first (Terraform doesn't know about these; anything left inside a VPC
blocks `terraform destroy`), then Terraform, then IPAM.

- [ ] S3 interface endpoint `lab3-a-vpce-s3-interface` deleted (if not already
      deleted in step 4). State **deleted**.
- [ ] Security group `lab3-a-s3-interface-endpoint` deleted (only possible
      once the endpoint is gone; it would block deleting VPC A).
- [ ] Peering `lab3-pcx-a-b` deleted. The `pcx` routes in both private route
      tables go blackhole; `terraform destroy` removes the tables with them.
      Also remove any `0.0.0.0/0 → pcx` break-it route.
- [ ] S3 gateway endpoint `lab3-a-vpce-s3-gateway` deleted (its prefix-list
      route goes with it).
- [ ] Flow log `lab3-a-flow-logs` deleted (and one on VPC B, if you made one).
      Copy any query results you want into your notes first: `terraform
      destroy` deletes the log group.
- [ ] NAT gateway `lab3-a-nat` deleted (state **deleted**, a few minutes),
      **then** Elastic IP `lab3-a-nat-eip` released. Deleting the NAT doesn't
      release the EIP, and an idle EIP still bills.
- [ ] Reachability Analyzer paths `lab3-ra-a-to-igw` (and
      `lab3-ra-b-to-s3-vpce`) deleted, with their analyses.
- [ ] `terraform destroy` (with `AWS_PROFILE=ans-lab-tf` and
      `TF_VAR_ipam_pool_id` set) finished with no errors. `force_destroy` empties
      the bucket.
- [ ] IAM role `lab3-flow-logs` deleted (IAM console; its inline policy goes
      with it).
- [ ] IPAM → Pools → `lab3-pool-use1` → Allocations is empty. The VPC
      allocations are released when the VPCs are deleted, but IPAM can take a
      while to show it. Refresh, don't force it.
- [ ] Child pool `lab3-pool-use1` deleted (deprovision its CIDR first if the
      console asks), then top pool `lab3-pool-top`, then IPAM `lab3-ipam`. Or
      delete the IPAM with **cascade delete** on, which removes its scopes and
      pools too.
- [ ] The service-linked role `AWSServiceRoleForIPAM` can stay (free) or be
      deleted from IAM once the IPAM is gone.
- [ ] `AWS_PROFILE=ans-lab ../scripts/lab-leftovers.sh` ends with "All clear"
      (it now also checks IPAMs, peering connections, Flow Logs and
      Reachability Analyzer paths).
- [ ] Cost seen noted in `notes/ans/lab3.md` (the bill for NAT gateway hours
      and bytes, VPC endpoint hours, public IPv4, IPAM, Reachability Analyzer).
