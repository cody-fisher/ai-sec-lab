# 01 Ollama on Windows, reached from WSL

Install session: 2026-12-02. Decision record: ADR 0012.

## What it is

Ollama runs open-weight models locally and serves them over an HTTP API
on port 11434. It runs natively on Windows, so it uses the NVIDIA GPU
through the Windows driver with no extra setup. WSL, and later the kind
cluster, call it over the network.

The API has no authentication. Anyone who can reach the port can use the
GPU, list and pull models, and run any prompt. The network path is the
only control.

## Machine and install facts

- GPU: RTX 5060 Ti 16 GB (Blackwell).
- Driver: 610.88 (KMD), CUDA 13.3. `nvidia-smi` in WSL reports tool
  version 610.57.01; the Windows driver sits underneath.
- Ollama: 0.40.19, Windows installer (per user, no admin).
- Drives: C: Lexar NQ700 2TB NVMe (OS), D: Samsung 990 PRO 2TB NVMe
  (models).
- Model store: `OLLAMA_MODELS=D:\ollama\models`, a user environment
  variable set before the first pull.
- WSL networking: `nat` (the default), kept as is until after ANS-C01.
- Models: `qwen3:8b` (5.6 GB in VRAM). Still to pull: `gpt-oss:20b`,
  `qwen3:14b`.

Gotchas:

- `setx` only reaches new windows, and Ollama reads environment variables
  only at start. Quit from the tray, then start again from the Start
  menu.
- In PowerShell, use `curl.exe`. Plain `curl` is an alias for
  `Invoke-WebRequest`.
- Never install an NVIDIA Linux driver inside WSL.

## Benchmarks

Command: `ollama run qwen3:8b --verbose "say hi"`.

Cold run (first ever):

- Load: 22.3 s
- Prompt eval: 1.14 tokens/s
- Eval (generation): 26.2 tokens/s

Warm run (second run):

- Load: 2 ms
- Prompt eval: 66 tokens/s, but 11 of 12 tokens were cached, so the
  number means nothing
- Eval (generation): 76.4 tokens/s

`ollama ps`: 100% GPU, context 4096, runner llamacpp.

Lessons:

- The first run on a new GPU, driver and model includes one-off setup.
  Always benchmark on the second run.
- When `prompt eval cached` appears, the prompt-eval rate is meaningless.
  Measure it with a new, longer prompt.
- The default context of 4096 is too small for agents with long tool
  outputs. Raising it costs VRAM.

## Reaching it from WSL in NAT mode

In NAT mode, `localhost` inside WSL is WSL itself, not Windows. The first
test returned nothing because `-s` hid the "connection refused":

```bash
curl -s http://localhost:11434/api/version
```

Steps taken:

1. Admin PowerShell, scoped allow rule:

   ```powershell
   New-NetFirewallRule -DisplayName "Ollama from WSL" `
     -Direction Inbound -Protocol TCP -LocalPort 11434 `
     -RemoteAddress 172.16.0.0/12 -Action Allow
   ```

2. `setx OLLAMA_HOST 0.0.0.0:11434`, then quit and start Ollama again.
3. `Get-NetTCPConnection -LocalPort 11434 -State Listen` showed `::`.
   That is the dual-stack wildcard (IPv4 and IPv6) that Go uses for
   `0.0.0.0`, not a misconfiguration.
4. From Ubuntu (the host IP was 172.26.192.1 tonight):

   ```bash
   HOST_IP=$(ip route show | awk '/default/ {print $3}')
   curl -sS --max-time 3 "http://$HOST_IP:11434/api/version"
   ```

   It returned `{"version":"0.40.19"}`.

5. In `~/.bashrc`, computed because the gateway IP can change after a
   reboot:

   ```bash
   export OLLAMA_URL="http://$(ip route show \
     | awk '/default/ {print $3}'):11434"
   ```

## Security finding: auto-created firewall rules

After the bind change, the rule list showed two `ollama.exe` allow rules
besides the scoped one. Windows creates program-based rules like these,
from the security prompt or the installer. They are not limited to an
address range, so they would have exposed the unauthenticated API to
every device on the LAN.

Fix, disabled rather than deleted so it is reversible and Windows
usually stops asking again:

```powershell
Disable-NetFirewallRule -DisplayName "ollama.exe"
```

Verified after the fix:

- WSL still reaches Ollama, so its traffic goes through the scoped rule.
- A phone on the same Wi-Fi gets a timeout on `http://<PC LAN IP>:11434`.

Lesson: binding a service to all interfaces can quietly create broad
firewall rules. Always list them afterwards:

```powershell
Get-NetFirewallRule -DisplayName "*ollama*" |
  Format-Table DisplayName,Enabled,Direction,Action
```

## Final state

- Ollama listens on `::` port 11434 (all interfaces).
- The only enabled allow rule is "Ollama from WSL" (TCP 11434 from
  172.16.0.0/12).
- The two `ollama.exe` rules are disabled.
- Models on D:, 100% GPU.

## Still to do after ANS-C01

- [ ] Pull `gpt-oss:20b` and `qwen3:14b`; record warm benchmarks and
  VRAM use.
- [ ] Test from a pod, falling back to the host IP:

  ```bash
  kubectl run curl --rm -it --restart=Never \
    --image=curlimages/curl -- \
    curl -s http://host.docker.internal:11434/api/tags
  ```

- [ ] Try mirrored mode with kind. If pods reach a loopback-only Ollama,
  supersede ADR 0012.
