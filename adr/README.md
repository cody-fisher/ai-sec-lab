# Architecture decision records

Each file in this folder records one significant decision: the forces
behind it, what was decided, the options that lost, and what follows.
New decisions start from [template.md](template.md).

## Rules

- One decision per ADR. If the title needs "and", write two.
- The title states the decision, with a verb.
- Numbers are sequential and never reused: `NNNN-short-slug.md`.
- Write the ADR the same day as the decision, in the same PR as the
  change it explains.
- Once accepted, an ADR is not rewritten. A new ADR supersedes it, and
  the old one gets a single "Superseded by NNNN" line. Typos and broken
  links may be fixed.
- Every ADR names its negative consequences and a "revisit when" event.
- Every ADR fills in the "Security impact" line. "None" needs a reason:
  no change to identities, secrets, data flows, trust boundaries or
  exposure.
- If there is an impact, the same PR adds or updates the security review
  for that system in [`../security-reviews/`](../security-reviews/), and
  the ADR links to it with a short summary.

## When to write one

Write an ADR when at least two of these are true:

- The decision is hard or expensive to reverse.
- Real alternatives were weighed.
- It affects security, cost, or how others work in the repo.
- Someone will reasonably ask "why is it like this?"

Routine changes, version bumps and anything a commit message explains
well do not need one.

## Statuses

- Proposed: written, open for review.
- Accepted: in force.
- Superseded by NNNN: replaced by a later ADR.
- Deprecated: no longer applies, with no replacement.

## Index

Accepted unless marked otherwise.

- [0001](0001-bash-over-fish.md): Use bash instead of fish for lab work.
- [0002](0002-branching-and-merge-strategy.md): Branch per piece of
  work, squash-merge via PR, tag each phase.
- [0003](0003-commit-message-convention.md): PR titles use
  `area(scope): summary`; branch commits are free-form.
- [0004](0004-kind-for-local-cluster.md): Use kind for the local
  Kubernetes cluster.
- [0005](0005-defer-aws-mcp-connector.md): Don't give AI tools AWS
  access until a lab-only, least-privilege role exists.
- [0006](0006-learning-repos-private.md): Learning repos stay private;
  finished work is linked from ai-sec-lab. Proposed.
- [0007](0007-terraform-aws-credentials.md): Terraform runs as a scoped
  lab role with short-lived credentials.
- [0008](0008-claude-code-files-local-only.md): Claude Code files
  (`CLAUDE.md`, `BRIEF.md`, `.claude/`) stay out of git.
- [0009](0009-certification-labs.md): Certification labs: Terraform
  scaffolding, exam subject by hand, same-day teardown.
- [0010](0010-secret-scanning.md): Secret scanning before every commit
  (fails closed) and in CI.
- [0011](0011-cost-guardrails.md): Cost guardrails: nightly report and
  tagged auto-delete, deployed by admin.
- [0012](0012-ollama-on-windows.md): Run Ollama on Windows.
- [0013](0013-license-code-mit-writing-cc-by-nc-sa.md): License the code
  under MIT and the writing under CC BY-NC-SA 4.0.
