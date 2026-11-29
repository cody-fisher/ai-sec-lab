# Threat model: AWS lab access from the workstation

- **Date:** 2026-11-29
- **Decision record:** [ADR 0007](../adr/0007-terraform-aws-credentials.md)
- **Related:** [00-workstation-and-repo.md](00-workstation-and-repo.md)

## Scope

How I, Terraform and AI coding tools reach the lab AWS account from my
Windows 11 + WSL workstation. Covers the ANS-C01 labs; Phase 1 replaces
parts of it (Identity Center, GitHub Actions OIDC).

## Identities

- **Root user:** MFA, no access keys, used only for account settings.
- **Admin IAM user:** MFA; signs in to the CLI with `aws login` in WSL.
  No long-lived access keys.
- **`ans-lab-terraform` role:** what Terraform runs as. Assumed from the
  admin session through the `ans-lab` profile; sessions last at most 4 h.
- **`/ans-lab/*` instance roles:** created by lab Terraform for EC2
  instances; only `AmazonSSMManagedInstanceCore` and
  `AmazonS3ReadOnlyAccess` can be attached.
- **Claude Code and other AI tools:** no AWS identity at all.

## Data flow

```text
Browser sign-in (MFA)
  -> aws login (WSL, profile admin, temporary credentials)
    -> sts:AssumeRole ans-lab-terraform (profile ans-lab)
      -> terraform plan/apply (my shell only)
        -> AWS APIs in us-east-1 / us-west-2

Claude Code (WSL) -> writes .tf files only -> I review -> my shell runs it
Claude desktop app (Windows) -> no AWS credentials, no AWS MCP servers
```

## Trust boundaries and threats (STRIDE)

- **Workstation to AWS API**
  - Spoofing: stolen access keys reused from another machine.
  - Control: no long-lived keys; temporary credentials only; sign-in needs
    MFA.
- **AI tool to AWS**
  - Elevation of privilege: an agent runs AWS commands, or a tool finds
    credentials it was never given.
  - Control: AWS sign-in only in WSL; no AWS credentials on Windows; deny
    rules in `.claude/settings.json`; no AWS MCP servers or plugins.
- **Terraform to IAM**
  - Elevation of privilege: a plan creates an admin role and passes it to
    an EC2 instance.
  - Control: IAM changes limited to `/ans-lab/`; attach limited to two
    managed policies; `iam:PassRole` only to EC2.
- **Terraform to the account**
  - Tampering and cost: resources created in a forgotten Region or left
    running.
  - Control: Region deny outside `us-east-1` and `us-west-2`; $5 budget
    alert; same-day teardown checklist per lab.
- **Repo to GitHub**
  - Information disclosure: state files, VPN pre-shared keys or signing keys
    committed.
  - Control: `.gitignore` for state, `.env`, keys and VPN configs; gitleaks
    before every push.

## Incident that shaped this

On 2026-11-29 the local `aws-mcp` server in the Claude desktop app, which I
thought was disabled because its credentials had expired, came back online
with working credentials. Expired credentials are not a control: any tool
running as me can use whatever credentials appear on the machine later. The
server and the AWS plugin were removed, and AWS sign-in moved to WSL only.

## Blast radius

- **Admin session leaked:** full account access until the session expires.
  Mitigation: short sessions; sign in only when running a lab.
- **Lab role session leaked:** any non-IAM service in two Regions for up to
  4 h, including reading lab S3 buckets and creating costly resources. No
  changes to users, billing or other Regions.
- **Instance role leaked from an EC2 instance:** SSM agent actions and
  read-only S3.

Rollback steps for the role are in ADR 0007.

## Framework mapping

- **AWS Well-Architected, Security Pillar:** SEC 2 (manage authentication
  for people and machines: temporary credentials, MFA) and SEC 3 (manage
  permissions: least privilege, permission guardrails).
- **CIS AWS Foundations Benchmark:** identity controls for no root access
  keys, MFA on root and console users, and no long-lived user access keys.
- **OWASP Top 10 CI/CD Security Risks:** CICD-SEC-6, insufficient
  credential hygiene (applies again in Phase 1 Lab B).
- **OWASP Top 10 for LLM Applications 2025:** LLM06, excessive agency (an
  AI tool holding AWS access it doesn't need).

## Known gaps

- `PowerUserAccess` is broad within the two allowed Regions. Accepted for
  a single lab account; tightened in Phase 1.
- The role's trust policy has no `aws:MultiFactorAuthPresent` condition;
  MFA is enforced at the browser sign-in instead.
- The role and its policies were created by hand. Policy documents live in
  `projects/ans-labs/iam/` and move into Terraform in Phase 1 Lab B.
- Claude Code deny rules cover only its own tools and recognized commands,
  not a script that opens files itself. The control that holds is that no
  AWS credentials exist outside my WSL session.
- Any process running as me in WSL can use the `aws login` session while
  it's valid. Open question for Phase 4: sandboxing AI tools inside WSL.
