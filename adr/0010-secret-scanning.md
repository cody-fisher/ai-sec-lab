# 0010. Secret scanning before every commit and in CI

- **Status:** Accepted
- **Date:** 2026-12-01

## Context

The ANS labs put secrets on this machine next to the repos: VPN pre-shared
keys in downloaded configs and `vpn.env`, short-lived AWS credentials, and
tokens decoded with `jwt`/`b64d`. `gitleaks` was installed but only run by
hand, which the workstation threat model
([docs/00-workstation-and-repo.md](../docs/00-workstation-and-repo.md),
OWASP CICD-SEC-6) listed as a gap. ADR 0006 also requires a full-history
scan before any repo goes public.

## Decision

1. **A global pre-commit hook** in dotfiles (`core.hooksPath` →
   `git/hooks/pre-commit`) runs
   `gitleaks git --pre-commit --staged --redact` on every commit, in every
   repo on the machine, then hands over to the repo's own hook if it has one.
2. **It fails closed:** if gitleaks isn't installed, the commit is refused.
   `SKIP_GITLEAKS=1` skips it for one commit (e.g. a fresh machine before
   `brew bundle`).
3. **CI scans too:** `.github/workflows/gitleaks.yml` runs on pull requests
   and pushes to master, with actions pinned to commit SHAs and read-only
   permissions.
4. False positives are accepted per repo by fingerprint in
   `.gitleaksignore`, never by disabling the scan.

## Alternatives considered

- **pre-commit framework per repo.** Standard, but needs a config in every
  repo and is easy to forget on a new clone; the global hook covers every
  repo at once.
- **CI only.** Catches a secret after it's pushed, when it's already in
  GitHub's history and has to be rotated.
- **Fail open when gitleaks is missing.** Less friction, but a broken install
  would silently turn the control off.

## Consequences

- Secrets are caught before they enter history; CI catches anything
  committed with the hook skipped or from another machine.
- Every commit pays a second or so for the scan.
- `core.hooksPath` replaces `.git/hooks`, so repo-local hooks only run
  because the global hook calls them.
- First full-history scan (2026-11-29) was clean for ai-sec-lab,
  identity-labs and dotfiles.
