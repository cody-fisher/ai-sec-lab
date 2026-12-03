# 0003. PR titles use `area(scope): summary`; branch commits are free-form

- Status: Accepted
- Date: 2026-11-24
- Related: ADR 0002 (squash-merge via PR)
- Security impact: none, because it only sets how PR titles and commits are
  named; no change to identities, secrets, data flows, trust boundaries or
  exposure

## Context

With squash-merge ([ADR 0002](0002-branching-and-merge-strategy.md)), the PR
title becomes the commit on `master`, and the branch and its commits disappear
after merge. So the branch name (`notes/00-cluster`) is not visible in `git log`
on `master`. The commit subject is the only label left.

I want to scan the history and group it by area at the end of each phase,
without spending effort polishing commits that will be squashed away anyway.

## Decision

**PR titles** (and therefore commits on `master`) use:

```text
<area>(<optional scope>): <summary in imperative mood>
```

- `<area>` is the top-level folder the change lives in: `notes`, `clusters`,
  `projects`, `console`, `adr`. Use `docs` for the README and `chore` for repo
  housekeeping.
- `(<scope>)` is optional. Use it only when an area holds several distinct
  things, for example `projects(spire)` vs `projects(agentgateway)`. For
  `notes`, the scope usually adds nothing, because
  `git log -- notes/00-cluster.md` finds those commits anyway.
- Summary: lowercase, imperative ("describe…", "add…"), no trailing period,
  around 70 characters or fewer.

Examples:

```text
notes: describe what each system component does in the kind cluster
clusters: map NodePort 30080 to the host
projects(spire): deploy SPIRE server and agent on kind
adr: record branching and commit conventions
```

**Branch commits** are free-form. `add experiment results` is fine.

**Commit or PR bodies** are written only when they record something the diff
can't show: why a value was chosen, what was tried and rejected, side effects or
follow-ups. They aren't written to restate what changed.

## Options considered

1. Folder-based `area(scope): summary` on PR titles only. Chosen. History
   can be scanned and grouped by area with no effort spent on branch
   commits; the cost is that standard tooling needs custom type lists.
2. Conventional Commits types (`feat`, `fix`, `docs`, …). Rejected: a widely
   used standard, but those types describe changes to a product. Most
   changes here are notes, cluster config and experiments, so nearly
   everything would be `docs` or `feat` and the type would carry no
   information. Folder names map to how the repo is organized.
3. No convention. Rejected: fine for a few commits, but hard to scan or
   group once there are hundreds across six phases.
4. Same convention on every branch commit. Rejected: extra effort for
   commits that get squashed away.

## Consequences

- Positive: `git log --oneline master` can be scanned or filtered by area:
  `git log --oneline --grep '^projects'`.
- Positive: release notes per phase can be grouped by area.
- Negative: tools like `git-cliff` or `commitlint` would need custom type
  lists, because these aren't the standard Conventional Commits types.
- Negative: the convention is enforced by habit only.

## Verification

- `git log --format=%s master | grep -Ev '^[a-z-]+(\([^)]*\))?: '` prints
  only commits from before this ADR (2026-11-24).

## Known gaps and when to revisit

- No automated check. Revisit when: a PR title that breaks the convention
  lands on `master`; a PR title check in CI is a cheap fix.
