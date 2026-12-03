# 0011. Cost guardrails: nightly report and tagged auto-delete, deployed by admin

- Status: Accepted
- Date: 2026-12-01
- Related: ADR 0007, ADR 0009, `projects/ans-labs/guardrails/`
- Security impact: see `../security-reviews/02-cost-guardrails.md`

## Context

The certification labs (ADR 0009) create resources that bill by the hour in
my own account: Transit Gateway attachments, VPN connections, NAT gateways,
interface endpoints, load balancers, Elastic IPs. Teardown is manual and has
two halves (console, then Terraform), checked by `lab-leftovers.sh`. One
forgotten evening costs about $3.60 a day, most of a $5 monthly budget.

The first guardrail, a CloudFormation stack that stopped EC2 at night in one
Region, didn't help much: EC2 is a small part of a networking lab's bill.
Budget alerts tell me after the money is spent.

The lab role can't build this: it needs Lambda and Scheduler service roles
and customer-managed policies, which ADR 0007 keeps away from Terraform.

## Decision

1. One CloudFormation stack, `lab-cost-guardrails`, deployed by the admin
   profile in us-east-1, covering us-east-1, us-west-2 and global services.
2. **01:00 ET:** stop running instances (except `keep-running=true`) and
   email everything still billing, marked lab-tagged or not.
3. **05:00 and 05:30 ET:** delete billing resources tagged **both**
   `Project=ans-labs` and `DeleteBy=same-day`, in dependency order; the
   second pass finishes TGWs and customer gateways. The delete role's IAM
   policy only allows deletes on resources with both tags, so the tag rule
   holds even if the code is wrong.
4. **07:00 ET:** email again only if anything is still billing.
5. Untagged resources, VPCs, instances, IAM, CloudFront and Global
   Accelerator are never deleted, only reported.
6. A `DeletionState` parameter pauses the deletion passes for a lab that will
   run past 05:00.

## Options considered

1. One admin-deployed CloudFormation stack: nightly report and tag-scoped
   deletion. Chosen. A forgotten lab is removed before morning; the cost is
   an extra step for late labs and a tag that now carries delete rights.
2. Email only. Rejected: simplest and safest, but a missed email means the
   TGW and VPN bill all day.
3. Delete only the costliest items (VPNs, TGW attachments). Rejected: less
   code, but leaves NAT gateways, endpoints, load balancers and EIPs
   billing.
4. Terraform, as the lab role. Rejected: not possible without widening the
   role's IAM permissions, which ADR 0007 exists to prevent.
5. AWS Budgets actions. Rejected: can stop EC2/RDS or apply an IAM policy
   or SCP, but can't delete networking resources, and act only after the
   budget is hit.

## Consequences

- Positive: a lab left running costs at most about 8 hours of spend before
  it's removed, and I get an email either way.
- Negative: late labs need one extra step (`DeletionState=DISABLED`), or
  they lose their resources at 05:00 ET.
- Negative: `DeleteBy=same-day` is now a promise with teeth: only lab
  runbooks and Terraform `default_tags` may set it.
- Negative: after an overnight deletion, Terraform state is out of date;
  `tfp -destroy` and `tfa` still work because Terraform skips what's already
  gone.

## Security review

Full review:
[`security-reviews/02-cost-guardrails.md`](../security-reviews/02-cost-guardrails.md).

The main trust boundary is the delete function acting on lab resources,
limited by IAM conditions on both tags and the two lab Regions. The biggest
accepted risk is tag-based trust: anyone who can tag a resource can make it
deletable. That is accepted for a single-user account; a production version
would restrict who can set `DeleteBy` with an SCP or tag policy.

## Verification

- `aws cloudformation describe-stacks --profile admin --region us-east-1
  --stack-name lab-cost-guardrails` shows the stack and its `DeletionState`.
- A manual invoke of the report function (see the guardrails README) sends
  the email.
- The morning after a lab, `scripts/lab-leftovers.sh` reports nothing still
  billing.

## Known gaps and when to revisit

- Tag-based trust. Revisit when: the account gets a second user or joins an
  Organization, so an SCP or tag policy can restrict `DeleteBy`.
- Global services (CloudFront, Global Accelerator) are report-only. Revisit
  when: one of them is left running overnight.
