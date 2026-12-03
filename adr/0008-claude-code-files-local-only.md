# 0008. Claude Code files stay out of git

- Status: Accepted
- Date: 2026-12-01
- Related: ADR 0005, ADR 0006, ADR 0007, ADR 0009
- Security impact: see
  `../security-reviews/00-workstation-and-repo.md`

## Context

I work in this repo with Claude Code. It reads instruction files
(`CLAUDE.md`, per-lab `BRIEF.md`) and settings (`.claude/`) that say how it
should help: what it may run, what it must never read, how each lab is
split between code and console work.

Those files are written for an AI tool, not for a reader of the repo. They
contain operating rules (deny lists, "never run `terraform apply`"), drafts
of lab plans, and notes on my accounts and environment that don't belong in
a public portfolio. They also change often while I learn what instructions
work.

ADR 0006 keeps learning repos private for now, but this one is meant to go
public eventually, so its history should not need cleaning later.

## Decision

1. `CLAUDE.md`, `BRIEF.md` and `.claude/` are listed in `.git/info/exclude`
   (per clone, not `.gitignore`), so they never reach git or GitHub.
2. Anything a reader needs lives in tracked files instead. A lab's README
   holds its own summary, steps and expected results; it must make sense
   without the brief. Lab rules that matter to a reader are recorded as an
   ADR (0009).
3. The AI-safety rules that protect the account (no AWS access, no reading
   `~/.aws/`, state files or VPN configs) stay enforced locally in
   `.claude/settings.json` and are described in ADR 0005, ADR 0007 and
   `security-reviews/01-aws-lab-access.md`.

## Options considered

1. List them in `.git/info/exclude`. Chosen. Operating rules and
   environment notes never reach git, and the choice stays local to each
   clone; the cost is recreating the exclude list and instructions on every
   new clone.
2. Commit them. Rejected: shows how the lab is built with AI help, but
   publishes operating rules and environment details, and every wording
   tweak becomes a commit.
3. `.gitignore` entries. Rejected: works, but announces the file names in
   the repo and applies to every clone; `.git/info/exclude` keeps it a local
   choice.
4. A separate private repo for AI instructions. Rejected: more to keep in
   sync for little gain.

## Consequences

- Positive: operating rules, lab-plan drafts and environment notes stay out
  of the history of a repo that will go public.
- Negative: READMEs carry more: a lab README is the brief's public
  replacement (Lab 2's was rewritten for this).
- Negative: a new clone has no Claude Code instructions until I copy them
  in; the exclude list must be recreated too (it's not versioned).
- Follow-up: rules that are only in `CLAUDE.md` are invisible on GitHub, so
  any rule a reader would need to understand the code goes in an ADR or
  README.

## Security review

Full review:
[`security-reviews/00-workstation-and-repo.md`](../security-reviews/00-workstation-and-repo.md).

The trust boundary is AI tools to local credentials. The biggest accepted
risk is that the deny rules in `.claude/settings.json` exist only on this
clone and cover only Claude Code's own tools, not scripts that open files
themselves. OS-level sandboxing is a Phase 4 threat-model input.

## Verification

- `git ls-files | grep -E '(^|/)(CLAUDE|BRIEF)\.md$|^\.claude/'` prints
  nothing.
- `git check-ignore -v CLAUDE.md` names `.git/info/exclude`.

## Known gaps and when to revisit

- The exclude list and the instructions aren't versioned. Revisit when: the
  repo is cloned on a new machine; recreate both before the first commit.
