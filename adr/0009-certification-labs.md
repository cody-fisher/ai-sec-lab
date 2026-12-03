# 0009. Certification labs: Terraform scaffolding, exam subject by hand

- Status: Accepted
- Date: 2026-12-01
- Related: ADR 0007 (Terraform's AWS profile; amended by this ADR),
  ADR 0005, ADR 0011, `notes/ans/`
- Security impact: see `../security-reviews/01-aws-lab-access.md`

## Context

Alongside the phases I'm studying for AWS Advanced Networking (ANS-C01,
2026-12-12), then AWS Security Specialty (SCS-C03) and the CKA. The labs for
them (`projects/ans-labs/`, later `projects/scs-labs/`) exist to learn what
the exam asks: which console fields exist, what each setting does, how AWS
behaves when something breaks.

The README's principle is "nothing is clicked together by hand". Applied to
these labs, Terraform would build the exam subject too, and I'd learn the
resource arguments instead of the service. Exams ask about console options,
defaults and behavior, which you only see by building it.

The labs also run in my own paid account, so a forgotten Transit Gateway or
VPN bills every hour, and the account's guardrails (ADR 0007) limit what
Terraform may create.

## Decision

1. **Terraform builds the scaffolding only:** VPCs, instances, IAM instance
   profiles, log groups, anything the lab needs that isn't the exam topic.
2. **The exam subject is built by hand in the console** (for ANS: Transit
   Gateway, VPN, endpoints, load-balancer rules, CloudFront, WAF, Global
   Accelerator). Each lab README has a runbook table of those console steps,
   with names and tags, so a rebuild doesn't depend on memory.
3. **Local Terraform state, one root module per lab,** no remote backend.
   Every lab is built and destroyed the same day.
4. **Same-day teardown is checked, not assumed:** console resources first,
   then a reviewed destroy (`tfp -destroy`, `tfa`), then
   `scripts/lab-leftovers.sh` must report nothing still billing.
5. **I run every `terraform` and `aws` command myself.** AI tools write
   code and tell me what to run (ADR 0005, 0007). This includes `fmt`,
   `validate` and `init`.
6. **Terraform uses the `ans-lab-tf` profile** (amends 0007, which named
   `ans-lab`). It's a `credential_process` profile that calls
   `aws configure export-credentials --profile ans-lab`, because Terraform's
   AWS SDK can't read `aws login` credentials directly. Plain `aws` commands
   still use `ans-lab`.
7. **Results go in `notes/<cert>/`, commands in `reference/`.** Each lab
   ends with notes (what I built, console fields, break-it results, exam
   rules confirmed, cost) and with new commands added to the matching
   `reference/cli/` page.

## Options considered

1. Terraform for the scaffolding, the exam subject by hand, local state,
   same-day teardown. Chosen. I learn the console and the service defaults
   without rebuilding scaffolding each time; the cost is console work that
   isn't reproducible from code.
2. Everything in Terraform. Rejected: reproducible, but it teaches Terraform
   arguments instead of the console and the service's defaults, which is
   what the exam tests.
3. Everything by hand. Rejected: teaches the console, but rebuilding the
   scaffolding each time wastes lab hours and invites mistakes.
4. Remote state (S3). Rejected: useful for shared or long-lived stacks;
   these labs live for hours, have one user, and a state bucket is one more
   thing to clean up.

## Consequences

- Positive: same-day labs keep costs to a few dollars per lab.
- Negative: the "nothing clicked by hand" principle has an exception,
  limited to certification labs and linked from the README.
- Negative: console work isn't reproducible from code; the runbook tables
  and the notes are the record.
- Negative: teardown has two halves (console and Terraform), and order
  matters: a TGW attachment's network interface blocks deleting the VPC
  Terraform built.
- Negative: leaving a lab running overnight roughly doubles its cost.

## Security review

Full review:
[`security-reviews/01-aws-lab-access.md`](../security-reviews/01-aws-lab-access.md).

The trust boundary is Terraform to the AWS account, now through the
`ans-lab-tf` `credential_process` profile. The biggest accepted risk is
cost: resources left running in a forgotten lab. Same-day teardown,
`lab-leftovers.sh` and the nightly guardrails (ADR 0011) are the controls.

## Verification

- `aws sts get-caller-identity --profile ans-lab-tf` shows the
  `ans-lab-terraform` role.
- `grep -rn 'backend "' projects/ans-labs/` prints nothing.
- After each lab, `scripts/lab-leftovers.sh` reports nothing still billing.

## Known gaps and when to revisit

- The exception to "nothing clicked by hand" covers certification labs
  only. Revisit when: the CKA exam is done and no certification labs
  remain.
