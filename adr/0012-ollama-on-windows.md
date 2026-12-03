# 0012. Run Ollama on Windows, reached from WSL over NAT

- Status: Accepted
- Date: 2026-12-02
- Related: `notes/01-ollama.md`, ADR 0004 (kind for the local cluster)

## Context

The lab needs a local model server for the agent labs: the trifecta and
tool-poisoning demo now, agentgateway in Phase 3 and the MCP agent in
Phase 4. Callers run in WSL2 (scripts) and later in the kind cluster
(pods).

Constraints:

- The GPU is an RTX 5060 Ti 16 GB. The Windows NVIDIA driver (610.88) is
  the only driver; no NVIDIA Linux driver is installed inside WSL.
- WSL networking is in the default `nat` mode. Docker Desktop and the
  kind cluster depend on it, and the ANS-C01 exam is on 2026-12-12, so
  the mode should not change now.
- The Ollama API has no authentication. Anyone who can reach port 11434
  can run prompts, use the GPU, and list, pull or delete models.

## Decision

Run Ollama natively on Windows and expose it to WSL only:

1. Install with the Windows installer (per user). Store models on the
   Samsung 990 PRO with `OLLAMA_MODELS=D:\ollama\models`.
2. Set `OLLAMA_HOST=0.0.0.0:11434` so Ollama listens beyond loopback.
   Windows shows the socket as `::` (dual-stack wildcard).
3. Allow inbound TCP 11434 only from `172.16.0.0/12`, the range WSL and
   Docker use:

   ```powershell
   New-NetFirewallRule -DisplayName "Ollama from WSL" `
     -Direction Inbound -Protocol TCP -LocalPort 11434 `
     -RemoteAddress 172.16.0.0/12 -Action Allow
   ```

4. Disable the program-based `ollama.exe` allow rules that Windows
   creates automatically. They allow any remote address:

   ```powershell
   Disable-NetFirewallRule -DisplayName "ollama.exe"
   ```

5. Callers in WSL find the host through the default gateway:

   ```bash
   export OLLAMA_URL="http://$(ip route show \
     | awk '/default/ {print $3}'):11434"
   ```

## Options considered

1. Ollama on Windows, WSL in NAT mode, scoped firewall rule. Chosen.
   Native GPU path, no change to WSL or Docker networking, works today.
   The cost is a bind on all interfaces, so the firewall is the only
   barrier.
2. Ollama on Windows, WSL in mirrored mode, bind stays on `127.0.0.1`.
   Nothing faces the LAN and no firewall rule is needed, which is the
   tighter setup. Rejected for now: it changes networking for all of WSL,
   including Docker Desktop and kind port mappings, ten days before the
   exam. It is also unproven whether pods reach a loopback-only Ollama
   through `host.docker.internal`.
3. Ollama inside WSL. Rejected: the GPU path through WSL is less direct,
   it adds a second CUDA stack to maintain, and the host still needs a
   port proxy for Windows tools.
4. Ollama in a container on the kind cluster. Rejected for Phase 0: GPU
   passthrough into kind nodes adds setup with no learning value yet.
   Worth revisiting on the home-lab Proxmox host.

## Consequences

- Positive: full GPU speed (`qwen3:8b` at 76 tokens/s warm, 100% GPU).
  Models live on the fastest drive. WSL networking stays unchanged.
- Negative: the WSL host IP can change after a reboot, so `OLLAMA_URL`
  is computed in `~/.bashrc`, not hard-coded.
- Negative: any container or pod in `172.16.0.0/12` can call the API.
  This is intended for the labs, but a compromised pod gets free use of
  the model.
- Negative: Windows can recreate broad program rules (for example after
  an Ollama update). The rule list must be checked after updates.

## Threat model

Data flow: WSL script or kind pod, then the WSL virtual switch, then the
Windows host firewall, then Ollama on port 11434, then the GPU.

Trust boundary: the Windows host firewall. Ollama itself has no
authentication or authorization behind it.

STRIDE:

- Spoofing: any caller in the allowed range is trusted; no client
  identity. Accepted for the lab.
- Tampering: a caller can pull, overwrite or delete models through the
  API. Mitigation: none in Phase 0; a gateway in Phase 3.
- Repudiation: Ollama keeps no per-caller audit log. Accepted.
- Information disclosure: prompts and outputs travel as plain HTTP on
  the virtual switch. Accepted: the traffic stays on the host.
- Denial of service: one caller can hold the GPU with long requests.
  Accepted for a single-user lab.
- Elevation of privilege: none known; Ollama runs as the user, not
  as a service account.

Framework mapping: OWASP LLM Top 10 LLM10 (unbounded consumption) for
the open API, and the network-exposure risk in the OWASP Kubernetes Top
10 once pods call it.

## Blast radius and rollback

If the firewall scope fails, every device on the home network can use the
model and the GPU. No credentials or private data live in Ollama, so the
blast radius is compute and model integrity.

Rollback to loopback only:

```powershell
[Environment]::SetEnvironmentVariable("OLLAMA_HOST", $null, "User")
Remove-NetFirewallRule -DisplayName "Ollama from WSL"
```

Then quit Ollama from the tray and start it again.

## Verification

- `Get-NetTCPConnection -LocalPort 11434 -State Listen` shows `::`.
- `Get-NetFirewallRule -DisplayName "*ollama*"` shows only
  "Ollama from WSL" as enabled.
- From WSL, `curl -sS "$OLLAMA_URL/api/version"` returns a version.
- From a phone on the same Wi-Fi, `http://<PC LAN IP>:11434` times out.

## Known gaps and when to revisit

- No authentication or per-caller policy. Revisit in Phase 3, when
  agentgateway fronts Ollama with workload identity.
- Mirrored mode not yet tested. Revisit after the ANS-C01 exam: if pods
  reach a loopback-only Ollama, supersede this ADR.
- Pod access not yet tested (`host.docker.internal` or the host IP).
