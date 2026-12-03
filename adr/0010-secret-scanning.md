# 0010. Secret scanning before every commit and in CI

- Status: Accepted
- Date: 2026-12-01
- Related: ADR 0006 (full-history scan before a repo goes public)
- Security impact: see
  `../security-reviews/00-workstation-and-repo.md`

## Context

The ANS labs put secrets on this machine next to the repos: VPN pre-shared
keys in downloaded configs and `vpn.env`, short-lived AWS credentials, and
tokens decoded with `jwt`/`b64d`. `gitleaks` was installed but only run by
hand, which the workstation threat model
([security-reviews/00-workstation-and-repo.md](../security-reviews/00-workstation-and-repo.md),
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

## Options considered

1. A global pre-commit hook that fails closed, plus a CI scan. Chosen.
   Secrets are caught before they enter history in every repo at once; the
   cost is a second or so per commit.
2. pre-commit framework per repo. Rejected: standard, but needs a config in
   every repo and is easy to forget on a new clone; the global hook covers
   every repo at once.
3. CI only. Rejected: catches a secret after it's pushed, when it's already
   in GitHub's history and has to be rotated.
4. Fail open when gitleaks is missing. Rejected: less friction, but a broken
   install would silently turn the control off.

## Consequences

- Positive: secrets are caught before they enter history; CI catches
  anything committed with the hook skipped or from another machine.
- Negative: every commit pays a second or so for the scan.
- Negative: `core.hooksPath` replaces `.git/hooks`, so repo-local hooks only
  run because the global hook calls them.

## Security review

Full review:
[`security-reviews/00-workstation-and-repo.md`](../security-reviews/00-workstation-and-repo.md).

The trust boundary is the workstation to GitHub. The biggest accepted risk
is that `SKIP_GITLEAKS=1` or `--no-verify` skips the hook; the CI scan is
the backstop, so this is accepted rather than scheduled for a fix.

## Verification

- `git config --global core.hooksPath` points at the dotfiles
  `git/hooks` folder.
- With gitleaks off the `PATH`, `git commit` is refused.
- The gitleaks workflow runs on every pull request.
- First full-history scan (2026-11-29) was clean for ai-sec-lab,
  identity-labs and dotfiles.

## Known gaps and when to revisit

- The hook can be skipped for a commit. Revisit when: the CI scan finds a
  secret the hook should have stopped.
