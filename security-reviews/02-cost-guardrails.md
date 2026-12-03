# Security review: lab cost guardrails

_Date: 2026-12-01 · Scope: the `lab-cost-guardrails` CloudFormation stack
([projects/ans-labs/guardrails](../projects/ans-labs/guardrails/)) ·
Related: ADR 0007, 0010, 0011 · Status: draft_

## 1. Threat model

**What I'm protecting:** the lab account's budget ($5/month), and the
resources in it that aren't lab resources (they must never be deleted by
automation).

**Data flow and trust boundaries:**

1. EventBridge Scheduler → invokes two Lambda functions (scheduler role:
   `lambda:InvokeFunction` on those two only; `aws:SourceAccount` condition).
2. Report function → EC2/ELB/CloudFront/Global Accelerator describe APIs,
   `ec2:StopInstances` in two Regions, SNS publish.
3. Delete function → describe APIs plus delete actions **conditioned on**
   `Project=ans-labs` and `DeleteBy=same-day` tags and the two lab Regions.
4. SNS (AWS-managed key) → the account's Operations contact (nightly
   reports, deletion results). Cost Anomaly Detection emails the Billing
   contact directly. `deploy.sh` reads both addresses from the account's
   alternate contacts at deploy time, so no address is committed.
5. Deployed and changed only by the admin profile; the lab role
   (`ans-lab-terraform`) can't create these service roles (ADR 0007).

| Boundary | Spoofing | Tampering | Repudiation | Info disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| 1. Scheduler → Lambda | Another principal invokes the delete function | Schedule edited to run mid-lab | n/a | n/a | Deletion during a late lab | n/a |
| 2. Report function → describe APIs, stop instances | n/a | A bug or edit stops instances a late lab still needs (only `keep-running=true` is spared) | Log group + email list every stop | Describe calls are read-only; their output goes only to the log group and the email | Throttling or a timeout leaves resources out of the report; the 07:00 pass checks again | The role can stop any instance in the two Regions, not only lab-tagged ones |
| 3. Delete function → EC2/ELB | n/a | Someone tags a non-lab resource `DeleteBy=same-day` and it's deleted | Log group + email list every action | n/a | Deletes something a lab still needs | Role used to delete outside the tag scope (blocked by IAM conditions) |
| 4. SNS → email | Fake "all clear" email | n/a | n/a | Resource IDs and IPs in email | Unconfirmed subscription: silent failure | n/a |
| 5. Admin profile → stack | Anyone holding my admin session can redeploy it | A redeploy changes the template, or leaves `DeletionState=DISABLED` on after a late lab | CloudFormation stack events and CloudTrail record each deploy | Contact addresses come from the account at deploy time, not from the repo | Deleting the stack removes the safety net; `lab-leftovers.sh` still works | The stack creates IAM roles, so an edited template could widen the delete role. Control: template changes go through a PR |

## 2. Framework mapping

| Framework item | Applies because | How it's handled | Status |
| --- | --- | --- | --- |
| AWS Well-Architected Framework (2024) **(verify)**, Cost Optimization Pillar: COST02 (governance) / COST04 (decommission resources) | Labs are same-day by design, but people forget | Nightly report, tagged deletion, budget alerts, Cost Anomaly Detection (optional) | done |
| AWS Well-Architected Framework (2024) **(verify)**, Security Pillar: SEC03 (least privilege) | Automation that can delete must be tightly scoped | Separate report/delete roles; deletes need both tags and a lab Region; describe is read-only | done |
| OWASP Top 10 CI/CD Security Risks (2022): CICD-SEC-10 Insufficient Logging and Visibility | Automated deletes must be traceable | Per-run logs (14 days), email per pass, CloudTrail management events | partial: CloudTrail not reviewed |

## 3. Blast radius and rollback

| If this goes wrong | What breaks | How I'd notice | How I undo it |
| --- | --- | --- | --- |
| Deletes during a lab past 05:00 ET | The lab's VPNs/TGW/EIPs vanish | Tunnels drop; deletion email | Set `DeletionState=DISABLED` before late labs; rebuild from the runbook |
| A non-lab resource carries both tags | It's deleted | Deletion email names it | Only lab runbooks and Terraform `default_tags` set `DeleteBy=same-day`; don't reuse the tag elsewhere |
| Bug in the delete code | Wrong order or failed deletes | `FAILED` lines in the email | Fix the template; the IAM conditions stop it reaching untagged resources |
| Email not confirmed or filtered | No reports | Nothing arrives after a lab | Confirm the subscription; test with a manual invoke |
| Stack deleted or schedule disabled | No safety net | `lab-leftovers.sh` still works | Redeploy |

## 4. Least privilege

| Identity | Can do today | Needs to do | Action |
| --- | --- | --- | --- |
| Report function role | Describe billing resources; stop instances in 2 Regions; publish to one topic | Same | Keep |
| Delete function role | Describe; delete 10 resource types **only if both tags are present**, in 2 Regions; publish | Same | Keep; add a type only when a lab needs it |
| Scheduler role | Invoke the two functions | Same | Keep |
| Admin profile | Deploys/changes the stack | Same | Keep; the lab role can't create service roles by design |

## 5. Known gaps

- [ ] **Tag-based trust:** anyone who can tag resources can make them
  deletable. Acceptable in a single-user lab account; production would use an
  SCP or a tag policy that restricts who can set `DeleteBy`.
- [ ] **Global services are report-only:** a forgotten Global Accelerator
  keeps billing until I act on the email.
- [ ] **Stopped, not deleted:** stopped instances still bill for EBS storage
  (cents per day for lab volumes).
- [ ] **SNS uses the AWS-managed key:** messages hold resource IDs only; a
  customer-managed key isn't worth $1/month here.
- [ ] **No X-Ray tracing:** not worth it for a nightly 10-second job.

## Before sharing

- [x] `gitleaks` over the full history (pre-commit hook and CI, ADR 0010)
- [x] No long-lived credentials in the repo, CI or docs (the email is a deploy
  parameter, not committed)
- [ ] Images pinned by digest and signed; Actions pinned to a commit SHA: n/a
  (no images; Actions already pinned)
- [x] TLS on every hop; no secrets in logs, URLs or shell history
- [x] README links this review and lists the known gaps (guardrails README
  and root README)

## Change log

- 2026-12-01: created with the stack (ADR 0011).
- 2026-12-01: anomaly email on the existing Cost Anomaly Detection monitor,
  and a separate billing email address (PR #16).
- 2026-12-02: aligned with the template: STRIDE rows numbered, rows added
  for boundaries 2 and 5 (not checked yet), framework items named with
  their list and edition (best effort), change log added. Rows 2 and 5
  filled in; data flow 4 updated for the two contact addresses from PR #16.
  Linked from the guardrails and root READMEs.
