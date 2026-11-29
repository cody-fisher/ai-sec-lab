# 0007. Terraform runs as a scoped lab role with short-lived credentials

- **Status:** Accepted
- **Date:** 2026-11-29
- **Amends:** 0005 (no AI tools with AWS access)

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

## Threat model

The data flow, trust boundaries, STRIDE threats, blast radius and framework
mapping are in
[docs/01-aws-lab-access.md](../docs/01-aws-lab-access.md).

## Consequences

### Benefits

- A leaked laptop file or a curious tool finds no reusable AWS secret.
- A bad plan can't touch IAM users, the admin user, billing, or other
  Regions.
- The pattern (a human signs in, then assumes a narrow role) is the same
  shape as Phase 1 Lab A (Identity Center) and Lab B (OIDC to a role), so it
  carries forward.

### Costs

- `aws login` has to be repeated when the session expires; assumed-role
  sessions last at most 4 h, so long lab days need a re-login.
- Terraform that needs other IAM actions (inline policies, other managed
  policies, service roles for new services) fails until the role's policy is
  widened on purpose.

### Known gaps

Listed in the threat model doc. The main one: `PowerUserAccess` is still
broad within the two allowed Regions.

## Rollback

```bash
aws iam delete-role-policy --profile admin \
  --role-name ans-lab-terraform \
  --policy-name lab-iam-and-regions
aws iam detach-role-policy --profile admin \
  --role-name ans-lab-terraform \
  --policy-arn arn:aws:iam::aws:policy/PowerUserAccess
aws iam delete-role --profile admin --role-name ans-lab-terraform
```

Then remove the `[profile ans-lab]` block from `~/.aws/config`.

## Alternatives considered

- **Admin IAM user access keys.** Simplest; rejected: permanent secret, full
  admin.
- **IAM Identity Center and Organizations now.** Best long-term; deferred to
  Phase 1 Lab A because joining an Organization may end the Free Tier
  credits and it costs about 4 h before the exam.
- **GitHub Actions OIDC for the ANS labs.** Right for CI; overkill for labs
  that are half console work. Planned for Phase 1 Lab B.
