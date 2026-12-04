# Lab 4 clean-up checklist

Console first, in this order (each one frees what the next needs), then
Terraform. Copy anything you want into `notes/ans/lab4.md` before deleting it
(sampled requests, WAF log lines, GA IPs).

- [ ] **Global Accelerator** `lab4-ga`: Edit → **disable**, wait for
      *Deployed* (a few minutes), then delete. If it refuses, delete the
      endpoint groups and the listener first. The static IPs are gone for good.
- [ ] **CloudFront** `lab4-cf`: **disable**, wait until *Deployed* (5–15 min),
      then delete. Deleting it also detaches `lab4-cf-acl`.
- [ ] CloudFront → Origin access → `lab4-oac` deleted.
- [ ] **WAF, CloudFront scope (Global)**: `lab4-cf-acl` → logging disabled →
      web ACL deleted; then IP set `lab4-ipset-me` deleted.
- [ ] **WAF, us-east-1**: `lab4-alb-acl` → disassociate `lab4-alb` → delete.
- [ ] **Firehose** stream `aws-waf-logs-lab` deleted, and the service role the
      console created for it (IAM → Roles, name starts with
      `KinesisFirehoseServiceRole-aws-waf-logs-lab`).
- [ ] **WAF log bucket** `aws-waf-logs-lab4-...`: Empty, then Delete.
- [ ] **us-east-1 ALB** `lab4-alb` deleted, then target groups
      `lab4-tg-web-1` and `lab4-tg-web-2` (only possible once no listener
      uses them).
- [ ] CloudFront **key group** `lab4-key-group`, then **public key**
      `lab4-signing-key` deleted (the key group first: it references the key).
- [ ] **Route 53** `lab.internal`: delete the three records (`app`, both
      `w`), then the hosted zone (only SOA and NS left).
- [ ] `terraform destroy` with `AWS_PROFILE=ans-lab-tf` (and without
      `TF_VAR_lock_alb_sg`) finished with no errors. It removes both Regions
      and empties the bucket (`force_destroy`), OAC policy included.
- [ ] Local secrets removed: `rm -rf keys/ .env` (the signing key and the
      origin secret; both are gitignored, and neither is any use after the lab).
- [ ] `AWS_PROFILE=ans-lab ../scripts/lab-leftovers.sh` ends with "All clear"
      (it now also checks WAF web ACLs, Firehose streams and lab S3 buckets).
- [ ] Cost seen noted in `notes/ans/lab4.md` (ALB hours, public IPv4, GA hours
      and DT-premium, WAF ACL/rule/request charges, CloudFront requests).
