# 0007. Terraform runs as a scoped lab role with short-lived credentials

- Status: Accepted
- Date: 2026-11-29
- Related: ADR 0005 (no AI tools with AWS access; amended by this ADR),
  ADR 0009 (Terraform's AWS profile; amends this ADR)
- Security impact: see `../security-reviews/01-aws-lab-access.md`

## Context

The ANS-C01 labs (`projects/ans-labs/`) are the first time Terraform in this
repo touches a real AWS account. The account is a single standalone account
on the paid plan with Free Tier credits; there is no AWS Organization yet
(joining one may end the credits, to be checked before Phase 1 Lab A).

Before today the only identities were the root user (MFA) and an admin IAM
user (MFA, admin permissions). Running Terraform with the admin user's
long-lived access keys would mean:

- a permanent secret on disk that any process running as me can read,
  including AI coding tools;
- every lab mistake (or a bad generated plan) runs with full admin rights,
  in any Region.

On 2026-11-29 the local `aws-mcp` server in the Claude desktop app,
configured earlier and assumed dead because its credentials had expired,
came back online with working credentials. That broke ADR 0005 without any
deliberate change, and showed that "credentials happen to be expired" is not
a control.

## Decision

1. **No long-lived access keys.** The admin IAM user signs in to the CLI
   with `aws login --profile admin` (browser sign-in with MFA; the CLI gets
   temporary credentials). No `aws_access_key_id` in `~/.aws/credentials`.
2. **AWS sign-in only in WSL.** Windows has no AWS CLI session. Tools on the
   Windows side (the Claude desktop app, its MCP servers) have no AWS
   credentials to find.
3. **Terraform runs as `ans-lab-terraform`,** assumed from the admin session
   through the `ans-lab` profile (`source_profile = admin`). The role has:
   - `PowerUserAccess` (every service except IAM, Organizations and account
     settings);
   - an inline policy `lab-iam-and-regions` that allows IAM changes only to
     roles and instance profiles under the path `/ans-lab/`, allows
     attaching only `AmazonSSMManagedInstanceCore` and
     `AmazonS3ReadOnlyAccess`, allows `iam:PassRole` only for `/ans-lab/`
     roles and only to EC2, and denies regional actions outside `us-east-1`
     and `us-west-2`;
   - a trust policy that only my admin IAM user can assume; maximum session
     4 h.
4. **Claude Code never gets AWS access** (unchanged from 0005). It writes
   Terraform; I run `plan`/`apply`/`destroy` in my own shell with
   `AWS_PROFILE=ans-lab`. `.claude/settings.json` denies `aws` and
   `terraform apply/destroy/import/state` commands and reads of `~/.aws/`,
   state files, `.env`, keys and VPN configs.
5. **MCP servers with AWS access are removed, not left expired.** The local
   `aws-mcp` server and the AWS plugin were removed from the Claude desktop
   app on 2026-11-29.
6. **Lab Terraform fits the role.** All IAM roles and instance profiles use
   `path = "/ans-lab/"`, and instance roles use only the two allowed managed
   policies (no inline policies).

## Options considered

1. Admin user signs in with `aws login`; Terraform assumes a scoped lab
   role. Chosen. No reusable AWS secret on disk and a bounded blast radius;
   the cost is a re-login at least every 4 h and IAM needs that must be
   widened on purpose.
2. Admin IAM user access keys. Rejected: simplest, but a permanent secret
   with full admin.
3. IAM Identity Center and Organizations now. Rejected for now: best
   long-term, but joining an Organization may end the Free Tier credits and
   it costs about 4 h before the exam. Deferred to Phase 1 Lab A.
4. GitHub Actions OIDC for the ANS labs. Rejected for now: right for CI;
   overkill for labs that are half console work. Planned for Phase 1 Lab B.

## Consequences

- Positive: a leaked laptop file or a curious tool finds no reusable AWS
  secret.
- Positive: a bad plan can't touch IAM users, the admin user, billing, or
  other Regions.
- Positive: the pattern (a human signs in, then assumes a narrow role) is
  the same shape as Phase 1 Lab A (Identity Center) and Lab B (OIDC to a
  role), so it carries forward.
- Negative: `aws login` has to be repeated when the session expires;
  assumed-role sessions last at most 4 h, so long lab days need a re-login.
- Negative: Terraform that needs other IAM actions (inline policies, other
  managed policies, service roles for new services) fails until the role's
  policy is widened on purpose.

## Security review

Full review:
[`security-reviews/01-aws-lab-access.md`](../security-reviews/01-aws-lab-access.md).

The main trust boundaries are the workstation and AI tools to the AWS API.
The biggest accepted risk is that `PowerUserAccess` is still broad within
the two allowed Regions; it is tightened in Phase 1. The review has the data
flow, STRIDE table, framework mapping, blast radius and the rollback
commands for the role.

## Verification

- `aws sts get-caller-identity --profile ans-lab` shows an assumed-role ARN
  for `ans-lab-terraform`.
- `aws iam list-users --profile ans-lab` is denied.
- `grep -c aws_access_key_id ~/.aws/credentials` finds nothing.
- On Windows, there is no `%USERPROFILE%\.aws` folder, and the Claude
  desktop app lists no AWS MCP server or plugin.

## Known gaps and when to revisit

- `PowerUserAccess` is broad within the two allowed Regions. Revisit when:
  Phase 1 starts; the full list of gaps is in the review.
- No Organization or Identity Center yet. Revisit when: Phase 1 Lab A,
  after checking whether joining an Organization ends the Free Tier
  credits.
