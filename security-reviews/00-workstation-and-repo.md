# Security review: lab workstation, dotfiles and `ai-sec-lab` repo

_Date: 2026-11-26 · Scope: Phase 0 setup (WSL2 + Docker Desktop + kind,
dotfiles, GitHub repos and auth, iPhone Shortcut, AI tooling) · Related:
ADR 0002, 0004, 0005, 0006, 0008, 0010 · Status: draft_

## 1. Threat model

**What I'm protecting:**

- GitHub account and tokens (gh CLI token, iPhone Shortcut token)
- SSH key `id_ed25519`, which can push to every repo
- `~/.kube/config` (cluster-admin on `lab`) and, later, `~/.aws/` and
  `~/.aws/sso/cache`
- Repos: `ai-sec-lab` (public since 2026-11-22), `identity-labs` and
  `dotfiles` (private)
- Integrity of `master` (ruleset: require PR, linear history, no force push)

**Data flow and trust boundaries:**

1. **Windows host ↔ WSL2 VM:** separate kernels, shared filesystem and network
   (NAT).
2. **WSL2 ↔ Docker Desktop / kind node containers:** the Docker socket is
   root-equivalent; kind nodes run as privileged containers.
3. **Workstation ↔ GitHub:** git over SSH (key + passphrase, keychain agent);
   `gh` over HTTPS (token in gnome-keyring).
4. **iPhone ↔ GitHub API:** Shortcut appends to `notes/til.md` on `master` using
   a token that relies on the admin bypass.
5. **AI tools ↔ local credentials:** Claude Code runs as my user; `Read` deny
   rules cover its file tools, not scripts that open files themselves.
6. **WSL / kind pods ↔ Ollama on Windows:** `OLLAMA_HOST=0.0.0.0:11434`,
   firewall limited to 172.16.0.0/12, no authentication on Ollama. Reviewed
   in full in [03-local-model-server.md](03-local-model-server.md).

| Boundary | Spoofing | Tampering | Repudiation | Info disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| 1. Windows ↔ WSL2 | WSL services forwarded to Windows `localhost` can't tell my tools from any other Windows process | Windows processes can write WSL files through `\\wsl$` (for example `~/.bashrc` or git hooks), and WSL can write Windows files through `/mnt/c` | n/a: one user on both sides | Windows tools running as me can reach `~/.ssh`, `~/.kube/config` and the `aws login` cache through `\\wsl.localhost` (checked 2026-12-02) | `wsl --shutdown`, Windows updates or sleep stop every lab | Any Windows process running as me can run `wsl -u root` without a password |
| 2. WSL2 ↔ Docker / kind | n/a: local socket, no network identity | Anyone with socket access can change kind node filesystems and the static-pod manifests | Docker socket calls aren't logged per caller | A container with host mounts can read WSL files; kind nodes hold the cluster CA keys in `/etc/kubernetes/pki` | A runaway pod or image pull fills disk or RAM inside the 20 GB WSL limit | Docker socket is root-equivalent; kind nodes are privileged containers |
| 3. Workstation ↔ GitHub | Stolen SSH key or gh token | Malicious commit pushed as me | Commits unsigned, so authorship can't be proven | Token in `~/.config/gh/hosts.yml` if keyring fails | Low | gh token's `repo` scope covers every repo I own (OAuth scopes aren't per-repo); `admin:public_key`, which would let a stolen token add its own SSH key, was removed 2026-12-02 |
| 4. iPhone ↔ GitHub | Lost or stolen phone uses the token | Writes straight to `master`, skipping review | No signature on Shortcut commits | Token stored in the Shortcut | Low | Admin bypass lets this token skip every ruleset |
| 5. AI tools ↔ credentials | n/a | Tool edits dotfiles or CI config | Hard to tell my edits from the tool's | A script reads `~/.kube/config`, `~/.aws/`, or uses the unlocked ssh-agent | Low | Tool inherits everything my user can do |
| 6. Pods ↔ Ollama | Any process in range can call it | n/a | No request log tied to a caller | Prompts visible to anything on the network path | A pod can hog the GPU | n/a |

## 2. Framework mapping

| Framework item | Applies because | How it's handled | Status |
| --- | --- | --- | --- |
| OWASP Top 10 CI/CD Security Risks (2022): CICD-SEC-1 Insufficient Flow Control | `master` should only change through reviewed PRs | Ruleset: require PR, squash only, block force push, linear history | partial: admin bypass and the Shortcut skip it |
| OWASP Top 10 CI/CD Security Risks (2022): CICD-SEC-2 Inadequate Identity and Access Management | Several tokens and keys can write to repos | gh token in keyring, SSH key with passphrase; Shortcut token scoped to one repo | partial: gh token's `repo` scope covers every repo; extra scopes removed 2026-12-02 |
| OWASP Top 10 CI/CD Security Risks (2022): CICD-SEC-6 Insufficient Credential Hygiene | Secrets could land in dotfiles or notes | Global gitleaks pre-commit hook from `dotfiles` (fails closed); gitleaks workflow on PRs and `master`; full-history scan clean 2026-11-29 | done: `SKIP_GITLEAKS=1` / `--no-verify` skip the hook, but CI still scans |
| OWASP Top 10 CI/CD Security Risks (2022): CICD-SEC-10 Insufficient Logging and Visibility | Need to know who changed what | GitHub audit log exists | gap: never reviewed; commits unsigned |
| OWASP Kubernetes Top 10 (2022): K01 Insecure Workload Configurations | kind nodes are privileged containers | Accepted for a local lab; API server and port mappings bound to 127.0.0.1 | gap: accepted for a local lab |
| OWASP Kubernetes Top 10 (2022): K03 Overly Permissive RBAC | My kubeconfig is cluster-admin | Single-user lab | gap: accepted now; CKA phase adds scoped users |
| OWASP Kubernetes Top 10 (2022): K10 Outdated Components | Toolchain and cluster age | Weekly `brew upgrade`; cluster recreated from `clusters/lab.yaml` | done |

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
| Me (GitHub owner) | Everything, including ruleset bypass | Admin, but normally through PRs | Keep the bypass on "Always" while the Shortcut needs it; then switch it to "For pull requests only" (ADR 0002) |
| iPhone Shortcut token | Fine-grained: `ai-sec-lab` only, Contents read/write, Metadata read, no account permissions, 3-month expiry; reaches `master` through the admin bypass | Append to one file in one repo | Scope done. Next: write to a `notes` branch or a separate notes repo, so it needs no bypass; renew before it expires |
| gh CLI token | `repo`, `read:org`, `gist`, `admin:ssh_signing_key` (checked 2026-12-02) | Repo and PR work; `admin:ssh_signing_key` once commit signing is set up | Done: `admin:public_key` removed. `repo`, `read:org` and `gist` are gh's minimum scopes and can't be removed |
| SSH key | Push to all repos | Same | Keep passphrase; add commit signing (optional item in Next up) |
| kubeconfig user | cluster-admin on `lab` | Same, for now | Revisit in Phase 2 |
| Claude Code | Anything my user can do, minus file-tool deny rules | Read and write repo files, run tests | Keep deny rules; turn on Claude Code's sandbox (`/sandbox`) so file and network limits are enforced by the OS |
| aws-mcp server | Nothing: removed 2026-11-29 from the desktop app and from Claude Code's user config. It had been connected with the management-account profile | Nothing (ADR 0005) | Done; `claude mcp list` should show no AWS server |

## 5. Known gaps

- [ ] **Shortcut needs the admin bypass.** Fine for a solo lab; in a team the
  bypass would defeat the ruleset. Fix with a scoped token on a separate branch
  or repo.
- [ ] **Commits aren't signed.** I can't prove authorship. Planned: SSH commit
  signing + ADR.
- [x] **No pre-commit secret scan.** Fixed 2026-11-29: `dotfiles` sets
  `core.hooksPath` to a gitleaks pre-commit hook for every repo, and
  `.github/workflows/gitleaks.yml` scans PRs and `master` as a backstop.
- [x] **Decoded tokens may land in shell history.** Fixed 2026-12-02:
  `HISTCONTROL=ignoreboth` already skipped commands with a leading space, and
  `jwt`/`b64d` now read stdin or the clipboard when given no argument, so a
  token never has to be on the command line (dotfiles PR #11).
- [ ] **AI tools can read local credentials through scripts.** Deny rules aren't
  OS-level. Tracked as a Phase 4 threat-model input.
- [ ] **Ollama has no authentication** once it listens on 0.0.0.0. The firewall
  rule limits the source range; a production version would put agentgateway with
  auth in front of it (Phase 3).
- [x] **kind port mapping listened on all interfaces.** `clusters/lab.yaml`
  mapped NodePort 30080 to host port 8080 with no `listenAddress`, so it
  listened on 0.0.0.0. Fixed 2026-12-02: `listenAddress` and
  `apiServerAddress` set to 127.0.0.1, cluster recreated, and
  `docker port lab-control-plane` shows only 127.0.0.1 for 6443 and 30080.
- [x] **gh token has extra scopes.** Fixed 2026-12-02: `admin:public_key`
  removed with `gh auth refresh`. `gist` stays because gh requires it, with
  `repo` and `read:org`, as its minimum.
- [ ] **Windows can read WSL home files.** ADR 0007 keeps AWS sign-in out of
  Windows, but Windows tools running as me can reach the WSL `aws login`
  cache, SSH key and kubeconfig through `\\wsl.localhost` (checked
  2026-12-02).
  Acceptable while no untrusted tool runs on Windows; a production version
  would keep credentials in a separate VM or a hardware-backed store.
- [ ] **`wsl -u root` needs no password.** Any Windows process running as me
  gets root in WSL. Accepted for a single-user workstation.

## Before sharing

- [x] `gitleaks git` over the full history of `ai-sec-lab`, `identity-labs` and
  `dotfiles`: clean on 2026-11-29 (36, 4 and 14 commits). Run again just before
  sharing.
- [x] No long-lived credentials in the repo, CI or docs (never committed;
  confirmed by the full-history scan above)
- [ ] Images pinned by digest and signed; Actions pinned to a commit SHA: n/a
  (no images yet; the gitleaks workflow's Actions are pinned, ADR 0010)
- [x] TLS or mTLS on every hop; no secrets in logs, URLs or shell history:
  git over SSH, `gh` over HTTPS; token helpers keep secrets off the command
  line (dotfiles PR #11)
- [x] README links this review and lists the known gaps (root README,
  "Security reviews")

## Change log

- 2026-11-26: created for the Phase 0 setup.
- 2026-11-29: `aws-mcp` server removed (ADR 0007); gitleaks pre-commit hook
  and CI workflow added, closing the secret-scan gap (recorded in ADR 0010).
- 2026-12-02: aligned with the template: framework items named with list and
  edition, statuses set to done, partial or gap, rows added for boundaries 1
  and 2, Ollama boundary linked to review 03, change log added. Linked from
  the root README.
- 2026-12-02: assumptions checked. Windows can reach WSL home files; the gh
  token has two extra scopes; the Shortcut token is already fine-grained;
  the kind port mapping listened on all interfaces (fixed in
  `clusters/lab.yaml`). New gaps: Windows reads of WSL files, passwordless
  `wsl -u root`, extra gh scopes.
- 2026-12-02: shell-history gap closed: `jwt` and `b64d` read stdin or the
  clipboard (dotfiles PR #11).
- 2026-12-02: kind cluster recreated with the localhost bindings; gap
  closed.
- 2026-12-02: gh token's `admin:public_key` scope removed; gap closed.
- 2026-12-02: corrected: `ai-sec-lab` has been public since it was created,
  so everything committed is published. Full-history gitleaks scan (45
  commits) clean; licenses added (ADR 0013).
