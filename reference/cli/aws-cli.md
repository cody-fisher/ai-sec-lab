# AWS CLI

Profiles (ADR 0007): `admin` signs in with `aws login`; `ans-lab` assumes the
`ans-lab-terraform` role from it; `ans-lab-tf` is a `credential_process`
profile for Terraform. Plain `aws` commands use `ans-lab`.

## Identity and profiles

| Command | What it does | Gotcha |
| --- | --- | --- |
| `aws login --profile admin` | Browser sign-in for the admin profile; short-lived credentials | Sessions expire (overnight at the latest). Always pass `--profile admin`: with `AWS_PROFILE=ans-lab-tf` set, a bare `aws login` tries to sign in to the credential_process profile |
| `aws sts get-caller-identity` | Which identity am I? Prints the ARN | First thing to run when anything says "access denied" or "expired" |
| `aws configure list-profiles` | Profiles in `~/.aws/config` | `awsp` uses it for tab completion |
| `awsp <profile>` / `awsp` / `awsp -` | Switch, show or unset `AWS_PROFILE` (dotfiles) | For one command, prefix instead: `AWS_PROFILE=ans-lab cmd` |
| `aws configure export-credentials --profile ans-lab --format process` | Prints resolved credentials in `credential_process` format | Behind the `ans-lab-tf` profile: Terraform's SDK can't read `aws login` credentials, so the CLI resolves them for it |
| `tfwho --expect ans-lab-terraform` | Profile, identity and Region; fails if the role is wrong (dotfiles) | `tfp` runs it first |

## Session Manager (shell on an instance, no SSH)

| Command | What it does | Gotcha |
| --- | --- | --- |
| `aws ssm start-session --target <instance-id>` | Opens a shell as `ssm-user`; then `sudo -i` | Needs `session-manager-plugin` installed locally (dotfiles README, restore step 5). The instance needs an instance profile with `AmazonSSMManagedInstanceCore` and outbound 443 |
| `aws ssm start-session --target "$(tfo -raw router_instance_id)"` | Same, ID straight from Terraform output | Idle sessions time out after ~20 min; background jobs in them stop |

## EC2 and VPN (describe calls)

| Command | What it does |
| --- | --- |
| `aws ec2 describe-instances --instance-ids <id> --query 'Reservations[].Instances[].State.Name' --output text` | State of one instance (confirms `terminated`) |
| `aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped` | Everything not terminated |
| `aws ec2 describe-transit-gateways --query "TransitGateways[?State!='deleted']"` | TGWs that still exist (same pattern for `describe-transit-gateway-attachments`, `describe-vpn-connections`, `describe-customer-gateways`, `describe-vpn-gateways`, `describe-nat-gateways`, `describe-vpc-endpoints`) |
| `aws ec2 describe-addresses` | Elastic IPs (billed even when unattached) |
| `aws ec2 describe-vpcs --query 'Vpcs[?IsDefault==\`false\`]'` | Non-default VPCs |

Deleted VPN, TGW and gateway objects stay visible in `describe-*` for a while
with `State=deleted`; filter on state, as above.

## Tagging API

| Command | What it does | Gotcha |
| --- | --- | --- |
| `aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=ans-labs` | Everything carrying a tag, across services | Doesn't filter by state and lists deleted resources for up to ~1 h. Confirm with a `describe-*` call before calling it a leftover |
| `AWS_PROFILE=ans-lab projects/ans-labs/scripts/lab-leftovers.sh` | Sweep of everything still billing in the lab Regions and global services | Exit 0 clean · 1 leftovers · 2 a check failed · 3 only the tagging API lists something (usually its lag) |

## CloudFormation

| Command | What it does |
| --- | --- |
| `aws cloudformation deploy --template-file t.yaml --stack-name s --parameter-overrides K=V --profile admin` | Create or update a stack |
| `aws cloudformation describe-stacks --stack-name s --query "Stacks[0].Outputs" --output table` | Stack outputs |
| `aws cloudformation delete-stack --stack-name s` then `aws cloudformation wait stack-delete-complete --stack-name s` | Delete and wait |

Console: a stack's **Template** tab shows the template it's running; copy it
before deleting a stack you didn't keep the source for.

## CloudWatch Logs Insights (console)

VPN tunnel logs, one stream per tunnel and type (`...-IKE.log`, `...-BGP.log`).
Set an absolute time range, then:

```text
fields @timestamp, @logStream, @message
| filter @logStream like /100.60.67.81/
| sort @timestamp asc
| limit 50
```
