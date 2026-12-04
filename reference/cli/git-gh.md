# git and gh

Every repo: a short branch, a PR, squash-merge (ADR 0002). Git aliases come
from dotfiles: `gal` lists them, `dothelp git` explains them.

## Branch → PR → merge

```bash
git switch -c <area>/<change>
git add -A && git commit -m "type(scope): summary"   # ADR 0003
git push -u origin HEAD
gh pr create --fill                                  # or --title/--body
gh pr checks <n>                                     # CI status
gh pr merge --squash --delete-branch
git switch master && git pull
git-gone                                             # delete local branches whose PR was merged
```

| Command | What it does |
| --- | --- |
| `gh pr list --state all --limit 10` | Recent PRs and whether they merged |
| `git log --oneline origin/master..mybranch` | Commits on my branch that master doesn't have |
| `git diff --stat origin/master...mybranch` | What a PR will show (three dots: since the branch point). Two dots compares the tips and shows master's newer work as removals |
| `git merge-tree --write-tree origin/master mybranch` | Would it merge cleanly? (no working-tree changes) |
| `git check-ignore -v <file>` | Which ignore rule hides a file (`.gitignore` or `.git/info/exclude`) |

### Bring master into a branch

When master moves on while a branch is open (another PR merged), `git pull
origin master` fails with "Diverging branches can't be fast-forwarded",
because pulls here are fast-forward only. Merge instead:

```bash
git fetch origin && git merge origin/master   # then git push; no force-push needed
```

A merge keeps the pushed branch as it is, and the PR's squash-merge flattens
the merge commit away. Rebasing also works, but it rewrites commits already
pushed, so it needs `git push --force-with-lease`.

## Secret scanning

| Command | What it does |
| --- | --- |
| (automatic) | Global pre-commit hook (`core.hooksPath` in dotfiles) runs `gitleaks git --pre-commit --staged --redact` on every commit |
| `SKIP_GITLEAKS=1 git commit …` | Skip once (fresh machine before `brew bundle`) |
| `gitleaks git --redact -v` | Scan a repo's full history |
| `.gitleaksignore` | Fingerprints of accepted false positives, per repo |

CI: `.github/workflows/gitleaks.yml` scans PRs and pushes to master.

## Notes

| Command | What it does |
| --- | --- |
| `til '#tag what I learned'` | Append to `notes/til.md` on master through the GitHub API (dotfiles) |
