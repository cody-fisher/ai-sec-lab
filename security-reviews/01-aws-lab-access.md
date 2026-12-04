# Security review: AWS lab access from the workstation

_Date: 2026-11-29 · Scope: how I, Terraform and AI coding tools reach the
lab AWS account from my Windows 11 + WSL workstation; covers the ANS-C01
labs, and Phase 1 replaces parts of it (Identity Center, GitHub Actions
OIDC) · Related: ADR 0005, 0007, 0009,
[00-workstation-and-repo.md](00-workstation-and-repo.md) · Status: draft_

## 1. Threat model

**What I'm protecting:**

- The lab AWS account: its IAM users, billing and the $5 monthly budget
- The credentials that reach it: the admin `aws login` session and
  `ans-lab-terraform` role sessions
- Lab resources and data in `us-east-1` and `us-west-2`, including lab S3
  buckets

**Data flow and trust boundaries:**

```text
Browser sign-in (MFA)
  -> aws login (WSL, profile admin, temporary credentials)
    -> sts:AssumeRole ans-lab-terraform (profile ans-lab)
      -> terraform plan/apply (my shell only, profile ans-lab-tf:
         credential_process -> aws configure export-credentials --profile ans-lab)
        -> AWS APIs in us-east-1 / us-west-2

Claude Code (WSL) -> writes .tf files only -> I review -> my shell runs it
Claude desktop app (Windows) -> no AWS credentials, no AWS MCP servers
```

1. **Workstation ↔ AWS API:** temporary credentials from `aws login`, MFA
   at the browser sign-in.
2. **AI tools ↔ AWS:** AI tools have no AWS identity; AWS sign-in exists
   only in WSL.
3. **Terraform ↔ IAM:** the lab role may change IAM only under
   `/ans-lab/`.
4. **Terraform ↔ the account:** the lab role acts only in `us-east-1` and
   `us-west-2`.
5. **Repo ↔ GitHub:** state files, VPN configs and keys sit next to the
   repo.

| Boundary | Spoofing | Tampering | Repudiation | Info disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| 1. Workstation ↔ AWS API | Stolen access keys reused from another machine. Control: no long-lived keys; temporary credentials only; sign-in needs MFA | n/a: TLS to AWS endpoints | Calls are attributable only through CloudTrail Event history, which keeps management events for 90 days; there is no trail (checked 2026-12-02) | Any process running as me can read the `aws login` cache under `~/.aws/` while it's valid | A session that expires mid-lab (4 h) stops Terraform until I sign in again | The admin session is full admin for its whole lifetime |
| 2. AI tools ↔ AWS | AWS can't tell an agent using my credentials from me | Prompt injection makes an agent change `.tf` files or `~/.aws/config` so my next apply does something else. Control: I read every plan before `apply` | If an agent did reach AWS, CloudTrail shows my session, not the agent | A tool reads cached credentials or `terraform.tfstate` (resource details, sometimes secrets). Control: deny rules on `~/.aws/` and state files | n/a | An agent runs AWS commands, or a tool finds credentials it was never given. Control: AWS sign-in only in WSL; no AWS credentials on Windows; deny rules in `.claude/settings.json`; no AWS MCP servers or plugins |
| 3. Terraform ↔ IAM | n/a | A plan rewrites an existing `/ans-lab/` role's trust policy to trust another principal. Control: plan review | IAM changes show under the `ans-lab-terraform` session, not my admin user's name | n/a | Detaching `AmazonSSMManagedInstanceCore` locks me out of lab instances (no SSH by design) | A plan creates an admin role and passes it to an EC2 instance. Control: IAM changes limited to `/ans-lab/`; attach limited to two managed policies; `iam:PassRole` only to EC2 |
| 4. Terraform ↔ the account | n/a | Resources created in a forgotten Region or left running (cost). Control: Region deny outside `us-east-1` and `us-west-2`; $5 budget alert; same-day teardown checklist per lab; nightly guardrails (ADR 0011) | Console-built and Terraform-built resources are told apart only by tags (`ManagedBy=console`) | A bad plan opens a lab S3 bucket or security group to the internet. Control: plan review; SG rules commented with why they exist | Leftover resources use up quotas (EIPs, VPCs per Region) and block the next lab | `PowerUserAccess` allows almost every non-IAM action in two Regions (known gap) |
| 5. Repo ↔ GitHub | n/a: covered in review 00 | An edited `.terraform.lock.hcl` points at different provider hashes. Control: lock file reviewed in PR diffs; `terraform init` checks hashes | n/a: covered in review 00 | State files, VPN pre-shared keys or signing keys committed. Control: `.gitignore` for state, `.env`, keys and VPN configs; gitleaks on every commit and in CI (ADR 0010). The repo is public, so anything committed is published: the account ID and admin user name were, in `iam/trust.json` (now placeholders) | n/a | n/a |

## 2. Framework mapping

| Framework item | Applies because | How it's handled | Status |
| --- | --- | --- | --- |
| AWS Well-Architected Framework (2024), Security Pillar: SEC 2 Manage authentication for people and machines | People and Terraform authenticate to the account | Temporary credentials, MFA at sign-in | done |
| AWS Well-Architected Framework (2024), Security Pillar: SEC 3 Manage permissions | Terraform and instance roles act in the account | Lab role limited to `/ans-lab/` IAM, two managed policies and two Regions | partial: `PowerUserAccess` is broad within the two Regions |
| CIS AWS Foundations Benchmark (v7.0.0): identity controls (no root access keys, MFA on root and console users, no long-lived user access keys) | The account has a root user and an admin IAM user | No root access keys; MFA on root and admin; admin uses `aws login`, no access keys | done |
| OWASP Top 10 CI/CD Security Risks (2022): CICD-SEC-6 Insufficient Credential Hygiene | State files, VPN pre-shared keys and keys sit next to the repo | `.gitignore`; gitleaks hook and CI (ADR 0010) | done; applies again in Phase 1 Lab B |
| OWASP Top 10 for LLM Applications (2026): Excessive Agency | An AI tool could hold AWS access it doesn't need | Claude Code has no AWS identity; no AWS MCP servers or plugins | partial: any process running as me in WSL can use the `aws login` session |

## 3. Blast radius and rollback

| If this goes wrong | What breaks | How I'd notice | How I undo it |
| --- | --- | --- | --- |
| Admin session leaked | Full account access until the session expires (kept short: I sign in only when running a lab) | CloudTrail Event history shows calls I didn't make; budget or anomaly email | Attach a deny-all policy conditioned on `aws:TokenIssueTime` before now to the admin user (what _Revoke active sessions_ does for roles), change the password, sign in again **(verify)** |
| Lab role session leaked | Any non-IAM service in two Regions for up to 4 h, including reading lab S3 buckets and creating costly resources. No changes to users, billing or other Regions | Resources I didn't build in the nightly guardrails email; CloudTrail calls from an unknown IP | IAM → Roles → `ans-lab-terraform` → _Revoke active sessions_; then `lab-leftovers.sh` and clean up |
| Instance role leaked from an EC2 instance | SSM agent actions and read-only S3 | CloudTrail calls with the instance role from outside the instance | _Revoke active sessions_ on the instance role; destroy the lab |
| The whole decision must be undone | — | — | Run the rollback below, then remove the `[profile ans-lab]` and `[profile ans-lab-tf]` blocks from `~/.aws/config` |

Rollback of the lab role:

```bash
aws iam delete-role-policy --profile admin \
  --role-name ans-lab-terraform \
  --policy-name lab-iam-and-regions
aws iam detach-role-policy --profile admin \
  --role-name ans-lab-terraform \
  --policy-arn arn:aws:iam::aws:policy/PowerUserAccess
aws iam delete-role --profile admin --role-name ans-lab-terraform
```

## 4. Least privilege

| Identity | Can do today | Needs to do | Action |
| --- | --- | --- | --- |
| Root user | Everything; MFA, no access keys | Account settings only | Keep; use only for account settings |
| Admin IAM user | Full admin; temporary CLI credentials from `aws login` in WSL; MFA | Assume the lab role; deploy the guardrails stack (ADR 0011) | Keep; sign in only when running a lab |
| `ans-lab-terraform` role | `PowerUserAccess` plus IAM under `/ans-lab/`, in `us-east-1` and `us-west-2`; 4 h sessions | Build lab scaffolding | Gap: tighten in Phase 1 |
| `/ans-lab/*` instance roles | `AmazonSSMManagedInstanceCore`, `AmazonS3ReadOnlyAccess` | Same | Keep |
| Claude Code and other AI tools | Nothing in AWS | Nothing (ADR 0005) | Keep |

## 5. Known gaps

- [ ] **`PowerUserAccess` is broad** within the two allowed Regions.
  Accepted for a single lab account; tightened in Phase 1.
- [ ] **No MFA condition on the role:** the trust policy has no
  `aws:MultiFactorAuthPresent` condition; MFA is enforced at the browser
  sign-in instead.
- [ ] **The role and its policies were created by hand.** Policy documents
  live in `projects/ans-labs/iam/` and move into Terraform in Phase 1 Lab B.
- [ ] **Claude Code deny rules aren't OS-level:** they cover only its own
  tools and recognized commands, not a script that opens files itself. The
  control that holds is that no AWS credentials exist outside my WSL
  session.
- [ ] **Any process running as me in WSL can use the `aws login` session**
  while it's valid. Open question for Phase 4: sandboxing AI tools inside
  WSL.
- [ ] **No CloudTrail trail** (checked 2026-12-02): ADR 0005 asked for
  CloudTrail, but only Event history exists, which keeps management events
  for 90 days. Acceptable for same-day labs; a production account would
  have an organization trail to a separate log account.
- [ ] **Account ID is public.** It was committed in
  `projects/ans-labs/iam/trust.json` (2026-11-30 to 2026-12-02) to a public
  repo; the file now uses placeholders, but git history keeps it. The admin
  user name published with it no longer exists: the user was renamed on
  2026-12-04 (same unique ID, so the role's trust policy followed). An
  account ID isn't a credential, and the user has MFA and no access keys, so
  this is accepted. Copies may already exist outside GitHub (204 unique
  cloners in 14 days, CI included), so rewriting history wouldn't undo it.
  Revisit after the ANS-C01 exam (2026-12-12): rewrite history with
  `git filter-repo` and ask GitHub Support to purge PR refs, if still wanted.
  A production team would keep account IDs out of public repos from the
  start (ADR 0013).

## Before sharing

- [x] `gitleaks` over the full history (pre-commit hook and CI, ADR 0010)
- [x] No long-lived credentials in the repo, CI or docs: no AWS access keys
  exist (ADR 0007)
- [ ] Images pinned by digest and signed; Actions pinned to a commit SHA: n/a
  (no images; Actions pinned, ADR 0010)
- [ ] TLS or mTLS on every hop; no secrets in logs, URLs or shell history
- [x] README links this review and lists the known gaps (root README,
  "Security reviews")

## Change log

- 2026-11-29: created with ADR 0007, after an incident: the local `aws-mcp`
  server in the Claude desktop app, which I thought was disabled because its
  credentials had expired, came back online with working credentials.
  Expired credentials are not a control: any tool running as me can use
  whatever credentials appear on the machine later. The server and the AWS
  plugin were removed, and AWS sign-in moved to WSL only.
- 2026-12-02: converted to the template; data flow updated for the
  `ans-lab-tf` profile (ADR 0009); role rollback moved here from ADR 0007;
  guardrails (ADR 0011) and the gitleaks hook (ADR 0010) added as controls.
  STRIDE and blast-radius cells completed, framework editions added, and no
  CloudTrail trail confirmed. Linked from the root README.
- 2026-12-02: the repo turned out to be public since creation: account ID
  and admin user name in `iam/trust.json` replaced with placeholders, and
  the exposure recorded as a known gap.
- 2026-12-04: admin IAM user renamed, so the user name published in git
  history no longer exists. Checked first that nothing referenced it by
  name (no direct or inline policies; access through the `Admins` group with
  `AdministratorAccess`). The unique ID was unchanged, the
  `ans-lab-terraform` trust policy followed the rename, and `tfwho --expect
  ans-lab-terraform` passed.
