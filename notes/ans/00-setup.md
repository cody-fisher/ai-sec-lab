# ANS labs: setup and groundwork (2026-11-29)

## Time vs plan

- Planned: setup 09:00–10:00, Lab 2 from 10:00.
- Actual: WSL outage + account/credential groundwork ran to ~__:__.
  Lab 2 started at __:__. Cut line (15:30) hit? __

## WSL wouldn't start

- Error: `Wsl/Service/CreateInstance/MountDisk/HCS/E_ACCESSDENIED` on
  `D:\WSL\Ubuntu\ext4.vhdx`.
- Ruled out: file attributes (only `Archive`, normal), permissions (SYSTEM full,
  my user via Authenticated Users), Defender (Controlled folder access off, no
  1123 events), disk (both SSDs Healthy, `chkdsk D: /scan` clean).
- Clue: `Get-DiskImage` gave Access denied even as admin → file locked.
  resmon showed no handle, so it was a Windows virtualization service.
- Fix: __ (restart / service restart). Distro name is `Ubuntu`, not
  `Ubuntu-24.04` (`wsl -l -v`).
- Lesson: E_ACCESSDENIED + healthy disk + correct permissions = a lock.
  `IsInRole('Administrator')` is wrong; use `[WindowsBuiltInRole]::Administrator`.
- To do: back up `ext4.vhdx` regularly; it's the only copy of the WSL setup.

## AWS account

- Paid plan with Free Tier credits; all services available. Transit Gateway
  console check passed.
- "Sign up for AWS (new)" accounts can't use TGW, Site-to-Site VPN, Global
  Accelerator or Identity Center, and no multi-Region. Not my case.
- Before Phase 1 Lab A: check whether joining an Organization ends my credits.
- $5 budget alert: done __

## Credentials (ADR 0007)

- `aws login --profile admin` in WSL only; no access keys on disk.
- Terraform runs as `ans-lab-terraform` (profile `ans-lab`): PowerUserAccess +
  IAM only under `/ans-lab/` + us-east-1/us-west-2 only. Max session 4 h.
- Verified: `get-caller-identity` shows the assumed role \_\_;
  `aws iam list-users` denied \_\_.
- Policy files: `projects/ans-labs/iam/`.

## AI tool access (ADR 0005)

- The local `aws-mcp` server in the Claude desktop app came back online with
  working credentials. I'd assumed expired credentials kept it off.
- Removed it from the desktop config and removed the AWS plugin; confirmed
  no local MCP servers after restart.
- Windows `~/.aws` check: __
- Phase 4 threat-model input: "expired" isn't a control. An AI tool can use
  whatever credentials appear on the machine, even later.

## Repo

- `projects/ans-labs/` in ai-sec-lab, branch `ans/labs`: CLAUDE.md, BRIEF.md
  per lab, .gitignore, deny rules.
- Claude Code files stay local (`.git/info/exclude`): ADR 0008, to write.
- Start Claude Code from the repo root so `.claude/settings.json` applies.
  Check with `/permissions`.
- Untracked files from earlier sessions: grouped into branches, after
  gitleaks.

## Dashboard

- Week plan on the dashboard was stale (Nov 26, before exam-first mode).
  The Sunday 22:32 roundup should refresh it.
