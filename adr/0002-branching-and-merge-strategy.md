# 0002. Branch per piece of work, squash-merge via PR, tag each phase

- Status: Accepted
- Date: 2026-11-22 (recorded 2026-11-24)
- Related: ADR 0003 (PR titles become the commits on `master`)
- Security impact: see
  `../security-reviews/00-workstation-and-repo.md`

## Context

This is a solo learning repo, but it is also a public portfolio. I want `master`
to read like a clean log of what I built and learned, and I want practice with
the same pull-request workflow I use at work. At the same time, a solo repo
shouldn't carry process that slows me down.

The repo also gets direct commits from outside the PR flow: an iPhone Shortcut
appends entries to `notes/til.md` through the GitHub API.

## Decision

1. **One branch per piece of work**, named `<area>/<short-name>` where `<area>`
   matches the top-level folder, for example `notes/00-cluster`,
   `clusters/nodeport-mapping`, `projects/spire-kind`.
2. **Merge through a pull request with squash-merge only.** Each PR becomes one
   commit on `master`, and the PR title becomes that commit's subject (see [ADR
   0003](0003-commit-message-convention.md)). Branch commits can be messy.
3. **GitHub ruleset on `master`** with these rules:
   - *Require a pull request before merging*: required approvals 0, allowed
     merge method *Squash* only. Changes reach `master` through a PR, and a PR
     merge needs no bypass.
   - *Restrict deletions*: `master` can't be deleted.
   - *Block force pushes*: history on `master` can't be rewritten.
   - *Require linear history*: no merge commits on `master`, which matches
     squash-only merging.

   *Repository admin* is the only bypass actor, set to *Always*. The bypass lets
   the iPhone Shortcut (and me, in an emergency) push to `master` directly;
   GitHub records each bypass.
4. **Annotated tag at the end of each phase**, for example `phase-0`, with a
   short summary of what the phase produced. GitHub release notes are generated
   from the PRs merged since the previous tag.

Repository settings that go with this:

- Settings → General → Pull Requests: allow squash merging only (merge commits
  and rebase merging off); default commit message *Pull request title and
  description*.
- Settings → General → Pull Requests: *Always suggest updating pull request
  branches* and *Automatically delete head branches* on. *Allow auto-merge*
  stays off until there are CI checks to wait for.
- The merge settings can be applied from the CLI so they're reproducible:

  ```bash
  gh repo edit <owner>/ai-sec-lab --enable-merge-commit=false --enable-rebase-merge=false \
    --enable-squash-merge --delete-branch-on-merge --allow-update-branch
  gh api -X PATCH repos/<owner>/ai-sec-lab \
    -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY
  ```

## Options considered

1. Branch per piece of work, squash-merge via PR, ruleset with an admin
   bypass. Chosen. `master` reads like a clean log and I practice the PR
   workflow; the cost is that branch commits are lost on `master` and the
   ruleset doesn't stop me.
2. Commit straight to `master`. Rejected: fastest, but the history becomes
   noisy work-in-progress and I don't practice the PR workflow.
3. Merge commits (no squash). Rejected: keeps every branch commit on
   `master`. That's useful when individual commits matter, but in a
   notes-heavy repo they mostly read like "fix typo".
4. Rebase-merge. Rejected: linear history like squash, but keeps every
   branch commit, which leads to the same noise.
5. Branch protection requiring reviews or status checks. Rejected: there's
   no second reviewer, and no CI yet worth gating on.
6. Ruleset with *Restrict updates* instead of *Require a pull request*.
   Rejected: tried first (2026-11-24) and dropped. *Restrict updates* lets
   only bypass actors update `master`, and merging a PR counts as an update,
   so every PR merge was blocked with "Cannot update this protected ref"
   unless I ticked the bypass checkbox. Bypassing on every merge would train
   me to ignore the rules.

## Consequences

- Positive: `git log --oneline master` shows one line per piece of work,
  which is easy to scan and feeds release notes per phase.
- Negative: branch-level detail (individual commits) is lost on `master`
  after the squash. If that history matters for a change, it belongs in the
  PR description, which GitHub keeps.
- Negative: **the ruleset doesn't stop me.** I'm the repository admin, and
  the bypass is set to *Always*, so I can still push to `master` directly.
  The rules block other tokens and collaborators, but for my own changes the
  workflow relies on habit. That's a deliberate trade-off to keep the iPhone
  Shortcut working.

## Security review

Full review:
[`security-reviews/00-workstation-and-repo.md`](../security-reviews/00-workstation-and-repo.md).

The trust boundaries are the workstation and the iPhone Shortcut writing to
GitHub. The biggest accepted risk is the admin bypass: the Shortcut's token
can write to `master` without a PR, so a leaked token skips every rule. It
gets fixed when the Shortcut moves to its own scoped token on a separate
branch or repo; no date is set.

## Verification

- Squash merging only, and head branches deleted on merge:
  `gh repo view <owner>/ai-sec-lab --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed,deleteBranchOnMerge`
- `gh api repos/<owner>/ai-sec-lab/rulesets` lists the `master` ruleset;
  Settings → Rules shows the four rules above and the admin bypass.
- `git tag -n` lists one annotated `phase-N` tag per finished phase.

## Known gaps and when to revisit

- The admin bypass is set to *Always*, so the ruleset relies on habit for
  my own changes. Revisit when: CI is added (for example `kubeconform` or
  `opa test` in Phase 1+): add a required status check, and consider giving
  the Shortcut its own narrowly scoped token with bypass, then setting the
  admin bypass to *For pull requests only*. Triggered 2026-11-29: the
  gitleaks workflow (ADR 0010) is the first CI check; the ruleset change is
  still to do and needs its own ADR.
