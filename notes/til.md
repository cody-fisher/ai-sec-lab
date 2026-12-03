# Today I Learned

Short, dated notes, one entry per thing learned. Newest at the bottom, because
the iPhone Shortcut appends to the end of this file.

Tags: `#bash` `#go` `#linux` `#k8s` `#aws` `#ans` `#identity` `#security` `#git`
`#wsl` `#ai`

## Searching

Filter by tag with grep (`\b` stops `#go` matching longer tags):

```bash
grep -E '#k8s\b' notes/til.md                      # one tag
grep -E '#aws\b' notes/til.md | grep -E '#identity\b'  # both tags
grep -oE '#[a-z0-9]+' notes/til.md | sort | uniq -c   # tag counts
```

Quick capture from the phone is fine as a one-liner, for example
`- 2026-11-26 #k8s kubectl explain deploy.spec.strategy shows field docs offline`.
Expand it into a full entry at the end of the session.

---

- 2026-11-29 #aws #identity `aws login` gives the CLI temporary credentials from
  a browser sign-in; no access keys on disk.
- 2026-11-29 #git `.git/info/exclude` is a local `.gitignore` that never gets committed.
- 2026-11-29 #wsl E_ACCESSDENIED on a .vhdx with a healthy disk and correct
  permissions means a file lock; check `Get-DiskImage` as admin, then restart.
- 2026-11-29 #security #identity An MCP server whose AWS credentials had
  "expired" came back online on its own; expired isn't a control.
- 2026-11-29 #aws #ans #identity NLB now does mTLS (verify mode only); ALB has
  had it since Nov 2023.
  - Verify mode only: the NLB checks the client cert against a trust store (PEM
    CA bundle). No passthrough mode like ALB has.
  - Order: chain to a trusted CA → optional identity filters → optional
    revocation check.
  - Client certs need `clientAuth` EKU if EKU is present; chain depth 4, 16 KB max.
  - Cert details (subject, serial, verify status) land in NLB access logs.
  - No TLS session resumption in verify mode.
- 2026-11-29 #git During a rebase, `--ours` is the branch you rebase onto;
  `--theirs` is your own commits.
- 2026-11-29 #bash `$(...)` strips all trailing newlines from command output;
  printf one back to normalize a file ending.
- 2026-11-29 #git During a rebase, `--ours` is the branch you rebase onto and
  `--theirs` is your own commits (the reverse of a merge).
- 2026-11-29 #git During a rebase, `--ours` is the branch you're rebasing onto
  and `--theirs` is your own commits (the reverse of a merge).
- 2026-11-29 #bash A quoted heredoc delimiter (<<'EOF') passes text exactly as
  typed: no $ expansion, no backticks run, apostrophes are fine.
- 2026-11-29 #ai A CLAUDE.md in a subfolder only loads when Claude Code reads
  files there; import it from the root CLAUDE.md with an @path line.
- 2026-11-29 #aws #bash Starship's aws module hides itself unless it finds keys,
  SSO or credential_process; aws login + role profiles need force_display =
  true.
