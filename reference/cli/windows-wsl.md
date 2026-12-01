# Windows and WSL

## WSL

| Command | Where | What it does |
| --- | --- | --- |
| `wsl -l -v` | PowerShell | Distros, state and WSL version. The distro is `Ubuntu`, not `Ubuntu-24.04` |
| `wsl --shutdown` | PowerShell | Stop every distro and the WSL VM |
| `/mnt/c/Users/<user>/…` | WSL | Windows drives from Linux |
| `wslpath 'C:\Users\…'` | WSL | Convert a Windows path |
| `winhome`, `open`, `pbcopy`/`pbpaste` | WSL | dotfiles helpers (`dothelp wsl`) |

## Windows troubleshooting (from the WSL outage)

| Command | What it does | Gotcha |
| --- | --- | --- |
| `Get-DiskImage -ImagePath D:\WSL\Ubuntu\ext4.vhdx` | Is the virtual disk attached or locked? | "Access denied" as admin = something holds a lock |
| `chkdsk D: /scan` | Online check of a volume | |
| `([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)` | Am I elevated? | `IsInRole('Administrator')` with a string gives the wrong answer |

`E_ACCESSDENIED` on the `.vhdx`, with a healthy disk and correct permissions,
meant a lock held by a Windows virtualisation service, not a permissions
problem.
