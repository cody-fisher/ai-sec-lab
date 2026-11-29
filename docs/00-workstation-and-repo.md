# Security review: lab workstation, dotfiles and `ai-sec-lab` repo

## _Date: 2026-11-26 · Scope: Phase 0 setup (WSL2 + Docker Desktop + kind, dotfiles, GitHub repos and auth, iPhone Shortcut, AI tooling) · Status: draft_

This is the worked example for the template. Items marked **(verify)** are assumptions to check on the machine, not confirmed facts.

## 1. Threat model

**What I'm protecting:**

- GitHub account and tokens (gh CLI token, iPhone Shortcut token)
- SSH key `id_ed25519`, which can push to every repo
- `~/.kube/config` (cluster-admin on `lab`) and, later, `~/.aws/` and `~/.aws/sso/cache`
- Private repos: `ai-sec-lab`, `identity-labs`, `dotfiles`
- Integrity of `master` (ruleset: require PR, linear history, no force push)

**Data flow and trust boundaries:**

1. **Windows host ↔ WSL2 VM:** separate kernels, shared filesystem and network (NAT).
2. **WSL2 ↔ Docker Desktop / kind node containers:** the Docker socket is root-equivalent; kind nodes run as privileged containers.
3. **Workstation ↔ GitHub:** git over SSH (key + passphrase, keychain agent); `gh` over HTTPS (token in gnome-keyring).
4. **iPhone ↔ GitHub API:** Shortcut appends to `notes/til.md` on `master` using a token that relies on the admin bypass.
5. **AI tools ↔ local credentials:** Claude Code runs as my user; `Read` deny rules cover its file tools, not scripts that open files themselves.
6. **WSL / kind pods ↔ Ollama on Windows (planned):** `OLLAMA_HOST=0.0.0.0:11434`, firewall limited to 172.16.0.0/12, no authentication on Ollama.

| Boundary | Spoofing | Tampering | Repudiation | Info disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| 3. Workstation ↔ GitHub | Stolen SSH key or gh token | Malicious commit pushed as me | Commits unsigned, so authorship can't be proven | Token in `~/.config/gh/hosts.yml` if keyring fails | Low | Token scopes broader than needed |
| 4. iPhone ↔ GitHub | Lost or stolen phone uses the token | Writes straight to `master`, skipping review | No signature on Shortcut commits | Token stored in the Shortcut | Low | Admin bypass lets this token skip every ruleset |
| 5. AI tools ↔ credentials | n/a | Tool edits dotfiles or CI config | Hard to tell my edits from the tool's | A script reads `~/.kube/config`, `~/.aws/`, or uses the unlocked ssh-agent | Low | Tool inherits everything my user can do |
| 6. Pods ↔ Ollama | Any process in range can call it | n/a | No request log tied to a caller | Prompts visible to anything on the network path | A pod can hog the GPU | n/a |

## 2. Framework mapping

| Framework item | Applies because | How it's handled | Status |
| --- | --- | --- | --- |
| OWASP CICD-SEC-1 Insufficient Flow Control | `master` should only change through reviewed PRs | Ruleset: require PR, squash only, block force push, linear history | Partial: admin bypass and the Shortcut skip it |
| OWASP CICD-SEC-2 Inadequate Identity and Access Management | Several tokens and keys can write to repos | gh token in keyring, SSH key with passphrase | Partial: token scopes not yet reviewed |
| OWASP CICD-SEC-6 Insufficient Credential Hygiene | Secrets could land in dotfiles or notes | Global gitleaks pre-commit hook from `dotfiles` (fails closed); gitleaks workflow on PRs and `master`; full-history scan clean 2026-11-29 | Done: `SKIP_GITLEAKS=1` / `--no-verify` skip the hook, but CI still scans |
| OWASP CICD-SEC-10 Insufficient Logging and Visibility | Need to know who changed what | GitHub audit log exists | Gap: never reviewed; commits unsigned |
| OWASP Kubernetes K01 Insecure Workload Configurations | kind nodes are privileged containers | Accepted for a local lab; never exposed beyond localhost | Accepted |
| OWASP Kubernetes K03 Overly Permissive RBAC | My kubeconfig is cluster-admin | Single-user lab | Accepted now; CKA phase adds scoped users |
| OWASP Kubernetes K10 Outdated Components | Toolchain and cluster age | Weekly `brew upgrade`; cluster recreated from `clusters/lab.yaml` | Done |

## 3. Blast radius and rollback

| If this goes wrong | What breaks | How I'd notice | How I undo it |
| --- | --- | --- | --- |
| kind cluster breaks or is misconfigured | Local labs only | `kubectl get nodes` fails | `kind delete cluster --name lab`, then recreate from `clusters/lab.yaml` (about 1 min) |
| Dotfiles change breaks the shell | New terminals error out | Shell prints errors on start | Remove the loader line from `~/.bashrc`, or restore `~/.bashrc.pre-dotfiles` |
| Shortcut token leaks | Anyone can write to `master` | Unexpected commits, GitHub audit log | Revoke the token, review recent `master` history, re-issue a narrower token |
| SSH key leaks | Push access to every repo | Unknown pushes, new deploy keys | Remove the key in GitHub settings, rotate, check audit log |
| Ruleset edited by mistake | Review gate gone | Direct pushes succeed | Re-apply settings from ADR 0002 |

## 4. Least privilege

| Identity | Can do today | Needs to do | Action |
| --- | --- | --- | --- |
| Me (GitHub owner) | Everything, including ruleset bypass | Admin, but normally through PRs | Keep; consider bypass "for pull requests only" if the plan allows it **(verify)** |
| iPhone Shortcut token | Write to `master` via admin bypass **(verify scopes)** | Append to one file in one repo | Fine-grained token: `ai-sec-lab` only, Contents read/write, 90-day expiry. Better: write to a `notes` branch or a separate notes repo, so it needs no bypass |
| gh CLI token | Scopes from browser login **(verify with `gh auth status`)** | Repo and PR work | Drop scopes you don't use |
| SSH key | Push to all repos | Same | Keep passphrase; add commit signing (optional item in Next up) |
| kubeconfig user | cluster-admin on `lab` | Same, for now | Revisit in Phase 2 |
| Claude Code | Anything my user can do, minus file-tool deny rules | Read and write repo files, run tests | Keep deny rules; turn on the sandbox for OS-level enforcement **(verify)** |
| aws-mcp server | Nothing: removed 2026-11-29 from the desktop app and from Claude Code's user config. It had been connected with the management-account profile | Nothing (ADR 0005) | Done; `claude mcp list` should show no AWS server |

## 5. Known gaps

- [ ] **Shortcut needs the admin bypass.** Fine for a solo lab; in a team the bypass would defeat the ruleset. Fix with a scoped token on a separate branch or repo.
- [ ] **Commits aren't signed.** I can't prove authorship. Planned: SSH commit signing + ADR.
- [x] **No pre-commit secret scan.** Fixed 2026-11-29: `dotfiles` sets `core.hooksPath` to a gitleaks pre-commit hook for every repo, and `.github/workflows/gitleaks.yml` scans PRs and `master` as a backstop.
- [ ] **Decoded tokens may land in shell history.** The `jwt`/`b64d` helpers are used on real tokens. Add `HISTCONTROL=ignorespace` and paste tokens with a leading space, or read them from the clipboard instead of the command line.
- [ ] **AI tools can read local credentials through scripts.** Deny rules aren't OS-level. Tracked as a Phase 4 threat-model input.
- [ ] **Ollama has no authentication** once it listens on 0.0.0.0. The firewall rule limits the source range; a production version would put agentgateway with auth in front of it (Phase 3).
- [ ] **kind API server bind address.** Default is localhost **(verify the port mapping in `clusters/lab.yaml` binds 127.0.0.1)**.

## Before sharing

- [x] `gitleaks git` over the full history of `ai-sec-lab`, `identity-labs` and `dotfiles`: clean on 2026-11-29 (36, 4 and 14 commits). Run again just before sharing.
- [x] No long-lived cloud credentials in any repo (never committed; confirmed by the full-history scan above)
- [ ] Images pinned by digest and signed: n/a yet
- [ ] Actions pinned to a commit SHA: n/a until Lab B
- [ ] README links this review and lists the known gaps
