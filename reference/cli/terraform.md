# Terraform

The aliases come from dotfiles (`dothelp tf`). Rules for the ANS labs: local
state, the owner runs every command, `AWS_PROFILE=ans-lab-tf`.

## The normal flow

```bash
awsp ans-lab-tf
tfp            # tfwho --expect (.tf-expect-role) → tfcheck → plan -out plan.tfplan → tfplan-summary
tfa            # terraform apply plan.tfplan: exactly the plan you reviewed
tfo            # outputs
```

| Command | What it does | Gotcha |
| --- | --- | --- |
| `tfp` | Role check, offline checks, plan to `plan.tfplan`, summary | Extra arguments go to `terraform plan`. `TFP_SKIP_CHECK=1 tfp` skips tfcheck |
| `tfa` | Applies `plan.tfplan` only | "Saved plan is stale" means state changed since the plan: run `tfp` again |
| `tfp -destroy` then `tfa` | Reviewed destroy: the summary shows every delete first | Delete console resources that live in Terraform's VPCs first (e.g. a TGW attachment's ENI blocks deleting the subnet, and the destroy hangs) |
| `tfo -raw <name>` | One output without quotes, for `$(...)` | `tfo -json \| jq` for everything |
| `tfsl` | `terraform state list`: what Terraform thinks exists | Empty after a destroy; reads local state only |
| `tfplan-summary [-p prefix] [plan]` | Totals, one line per resource, warnings for deletes, prefixes, 0.0.0.0/0 ingress | `../scripts/plan-summary.sh` adds the ADR 0007 checks |
| `terraform destroy` | Destroy without a saved plan | No alias on purpose; prefer `tfp -destroy` + `tfa` |

## Checks (no cloud calls)

| Command | What it does | Gotcha |
| --- | --- | --- |
| `tfcheck` | `fmt -check`, `validate`, `tflint`, `trivy config` | Runs `init -backend=false` if `.terraform/` is missing |
| `tflint --init` | Downloads the plugins pinned in `.tflint.hcl` | Once per repo; tflint comes from `go install …@v0.66.0` |
| `trivy config --skip-files '**/*.tfplan' .` | Misconfiguration scan | Saved plans embed the config from plan time: scanning them reports stale findings. Accept a finding with a `#trivy:ignore:AWS-0178` comment (the check ID) above the resource, plus a reason |

## Things that surprised me

- `aws_route_table` with no `route` blocks leaves routes added in the console
  alone; `route = []` would delete them.
- `lifecycle { ignore_changes = [user_data] }` means a changed bootstrap script
  doesn't reach a running instance: copy it over SSM, or
  `terraform apply -replace=aws_instance.<name>` (new EIP = rebuild what
  depended on the old one).
- `templatefile()` only interpolates `${...}`; bash's `$var` in a template is
  fine, `${var}` must be written `$${var}`.
- Homebrew core stopped at Terraform 1.5.7: install from HashiCorp's apt repo.
