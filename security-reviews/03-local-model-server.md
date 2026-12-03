# Security review: local model server (Ollama on Windows)

_Date: 2026-12-02 · Scope: Ollama on the Windows host, reached from WSL
now and from kind pods later · Related: ADR 0012,
[notes/01-ollama.md](../notes/01-ollama.md) · Status: draft_

## 1. Threat model

**What I'm protecting:**

- GPU time and availability for the agent labs
- Integrity of the model files in `D:\ollama\models`
- Prompts and outputs, which can carry lab data (the trifecta demo uses a
  fake secret)
- The Windows host: Ollama runs as my user

**Data flow and trust boundaries:**

1. **WSL ↔ Ollama:** scripts call `$OLLAMA_URL` (the WSL default gateway,
   port 11434) over plain HTTP. Ollama has no authentication.
2. **kind pods ↔ Ollama (planned):** the same path through the Docker
   network, via `host.docker.internal` or the host IP.
3. **LAN ↔ Windows host firewall:** the only enabled allow rule is
   "Ollama from WSL" (TCP 11434 from 172.16.0.0/12). The two
   auto-created `ollama.exe` rules are disabled.
4. **Ollama ↔ model registry:** outbound HTTPS for `ollama pull`.
5. **Ollama ↔ GPU and disk:** Windows NVIDIA driver 610.88; models on
   the Samsung 990 PRO.

| Boundary | Spoofing | Tampering | Repudiation | Info disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| 1–2. WSL and pods ↔ Ollama | Any process in 172.16.0.0/12 is trusted; no client identity | A caller pulls, overwrites or deletes models through the API | No request log tied to a caller | Prompts and outputs in plain HTTP on the virtual switch | One caller holds the GPU with long prompts | A compromised pod gets every API action, not just chat |
| 3. LAN ↔ host firewall | A LAN device reaches the API if a broad rule comes back (Ollama update, accepted prompt) | n/a | n/a | Same exposure as row 1, to the whole LAN | Same, from the LAN | Same, from the LAN |
| 4. Ollama ↔ registry | A model pulled from a spoofed or compromised source | Altered model weights or templates | n/a | n/a | n/a | A model-file parsing bug runs code as my user |
| 5. Ollama ↔ GPU and disk | n/a | Any process running as my Windows user can replace files in `D:\ollama\models` | n/a | Model files and the server log sit on my user's disk; at the default log level the log holds no prompts (checked 2026-12-02) | Other GPU work (games, other models) starves Ollama; a full `D:` stops pulls | A GPU driver bug runs code in the kernel; keep the driver updated |

## 2. Framework mapping

| Framework item | Applies because | How it's handled | Status |
| --- | --- | --- | --- |
| OWASP Top 10 for LLM Applications (2026): Unbounded Consumption | Unauthenticated API in front of one GPU | Firewall limits callers to the WSL/Docker range; single-user lab | partial: no rate limits until the gateway (Phase 3) |
| OWASP Top 10 for Agentic Applications (2026): ASI03 Identity and Privilege Abuse | Every caller in range has full API rights | Network scope only | gap: workload identity at agentgateway (Phase 3) |
| OWASP Top 10 for LLM Applications (2026): Supply Chain | Models come from a public registry | Only named, widely used models (`gpt-oss`, `qwen3`) | partial: no digest pinning or verification |
| OWASP Kubernetes Top 10 (2022): K07 Missing Network Segmentation Controls | Pods will call a service outside the cluster | Not yet: pods don't call Ollama | gap: egress policy planned for when pods call it |

## 3. Blast radius and rollback

| If this goes wrong | What breaks | How I'd notice | How I undo it |
| --- | --- | --- | --- |
| A broad `ollama.exe` allow rule comes back | LAN devices can use the GPU and the models | List the firewall rules after every Ollama update; phone test | `Disable-NetFirewallRule -DisplayName "ollama.exe"` |
| Ollama starts without `OLLAMA_HOST` | WSL can't reach it (fails closed) | `curl -sS "$OLLAMA_URL/api/version"` fails | Quit from the tray, start from the Start menu |
| A model is deleted or overwritten through the API | Labs fail or behave differently | `ollama list` changes; outputs change | `ollama pull` the model again |
| WSL host IP changes after a reboot | `OLLAMA_URL` is stale in open shells | `curl` fails | Open a new shell, or `source ~/.bashrc` |
| The whole decision must be undone | — | — | Remove the `OLLAMA_HOST` user variable, `Remove-NetFirewallRule -DisplayName "Ollama from WSL"`, restart Ollama |

## 4. Least privilege

| Identity | Can do today | Needs to do | Action |
| --- | --- | --- | --- |
| Ollama process | Everything my Windows user can do | Read and write `D:\ollama\models`, use the GPU, listen on 11434 | Accepted for the lab; production would use a dedicated service account |
| Callers in 172.16.0.0/12 | Every API action: chat, generate, pull, create, copy, delete | Chat and generate only | Gap until the gateway: allow only the chat endpoints |
| LAN devices | Nothing (blocked) | Nothing | Keep; recheck after updates |
| AI tools in WSL (Claude Code) | Call the API like any WSL process | Lab scripts need it | Accepted: Ollama holds no credentials |

## 5. Known gaps

- [ ] **No authentication or per-caller policy:** anything in the
  WSL/Docker range can use every API action. Production puts a gateway
  with workload identity and an endpoint allowlist in front (Phase 3).
- [ ] **Plain HTTP on the virtual switch:** acceptable while traffic
  stays on the host; the gateway adds TLS.
- [ ] **No per-caller request log:** the gateway adds access logs.
- [ ] **Models aren't pinned or verified:** record model digests after
  each pull.
- [ ] **Updates can recreate broad firewall rules:** list the rules after
  every Ollama update.
- [ ] **Mirrored networking and pod access untested:** if pods can reach
  a loopback-only Ollama, supersede ADR 0012 and drop the all-interfaces
  bind.
- [ ] **Ollama runs as my user:** a vulnerability in Ollama gives
  user-level access to the Windows host.

## Before sharing

- [ ] `gitleaks` over the full history
- [x] No long-lived credentials in the repo, CI or docs: Ollama uses none
- [ ] Images pinned by digest and signed; Actions pinned to a commit SHA:
  n/a
- [ ] TLS or mTLS on every hop: not yet (plain HTTP, see known gaps)
- [x] README links this review and lists the known gaps (root README,
  "Security reviews")

## Change log

- 2026-12-02: created from the threat model in ADR 0012. WSL access
  set up over NAT; two auto-created `ollama.exe` allow rules found and
  disabled; LAN access confirmed blocked with a phone test.
- 2026-12-02: row added for boundary 5; Ollama server log checked (no prompts);
  K07 status set to "gap" to match the template's statuses. Linked from the root
  README.
