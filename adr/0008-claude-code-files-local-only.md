# 0008. Claude Code files stay out of git

- **Status:** Accepted
- **Date:** 2026-12-01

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

ADR 0006 makes ai-sec-lab the repo I show people (learning repos stay
private), so its history should not need cleaning later.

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
   `docs/01-aws-lab-access.md`.

## Alternatives considered

- **Commit them.** Shows how the lab is built with AI help, but publishes
  operating rules and environment details, and every wording tweak becomes
  a commit.
- **`.gitignore` entries.** Works, but announces the file names in the repo
  and applies to every clone; `.git/info/exclude` keeps it a local choice.
- **A separate private repo for AI instructions.** More to keep in sync for
  little gain.

## Consequences

- READMEs carry more: a lab README is the brief's public replacement (Lab 2's
  was rewritten for this).
- A new clone has no Claude Code instructions until I copy them in; the
  exclude list must be recreated too (it's not versioned).
- Rules that are only in `CLAUDE.md` are invisible on GitHub, so any rule a
  reader would need to understand the code goes in an ADR or README.
