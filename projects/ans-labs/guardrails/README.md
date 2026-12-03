# Lab cost guardrails

A safety net for the lab account ([ADR 0011](../../../adr/0011-cost-guardrails.md)):
if a lab is left running, this stack stops its instances overnight, emails
what's still billing, and deletes the lab-tagged resources before morning.
It replaces the earlier `lab-auto-stop` stack, which only stopped EC2 in one
Region. It doesn't replace the clean-up checklist or `lab-leftovers.sh`; it
catches what they miss.

Security review, including the known gaps:
[security-reviews/02-cost-guardrails.md](../../../security-reviews/02-cost-guardrails.md).

## What runs when (US Eastern time)

| Time | Function | What it does |
| --- | --- | --- |
| 01:00 | report | Stops running EC2 instances (except `keep-running=true`) in us-east-1 and us-west-2, then emails everything still billing: EIPs, NAT gateways, VPNs, TGWs and attachments, interface endpoints, load balancers, enabled CloudFront distributions, Global Accelerator. Each item is marked *lab-tagged* or *NOT TAGGED, delete by hand* |
| 05:00 | delete | Deletes resources tagged **both** `Project=ans-labs` and `DeleteBy=same-day`, in dependency order: load balancers, NAT gateways, endpoints, VPNs, TGW attachments, TGWs, customer gateways, EIPs. Emails what it did |
| 05:30 | delete | Second pass: TGWs and customer gateways whose attachments or VPNs were still deleting at 05:00 |
| 07:00 | report | Emails only if anything is still there. No email = clean |

No email when there's nothing to report.

**What it never deletes:** anything without both tags; VPCs, subnets and
instances (instances are stopped, not terminated); IAM; CloudFront and Global
Accelerator (reported only; their deletion takes several slow steps).

**Two safety layers:** the code only acts on lab-tagged resources, and the
delete role's IAM policy only allows those actions on resources carrying both
tags, in the two lab Regions. A bug in the code can't delete anything else.

**Tag console resources.** Untagged console resources are reported but never
deleted. The lab runbooks tag everything; Terraform adds the tags through
`default_tags`.

## Deploy (you, as admin)

```bash
aws login --profile admin
cd projects/ans-labs/guardrails
./deploy.sh
```

`deploy.sh` reads the account's **alternate contacts** (*Account settings →
Alternate contacts*), so no address is typed or committed:

| Parameter | Comes from | Gets |
| --- | --- | --- |
| `NotificationEmail` | Operations contact | Nightly reports and deletion results |
| `AnomalyEmail` | Billing contact | Cost Anomaly Detection alerts |
| `ExistingAnomalyMonitorArn` | AWS's `Default-Services-Monitor`, if it exists | The monitor the anomaly email attaches to |

It prints what it found and asks before deploying. Extra `Key=Value`
overrides go after it, e.g. `./deploy.sh DeletionState=DISABLED`. Contacts
are read at deploy time: change one in Account settings, run it again.

Then click **Confirm subscription** in the email from AWS Notifications (sent
to the Operations contact). The reports go nowhere until you do. Anomaly
emails come straight from Cost Anomaly Detection; nothing to confirm.

**Cost Anomaly Detection:** daily email when an anomaly's impact reaches
`AnomalyThresholdUSD` (default $3, about one forgotten lab day). AWS's own
subscription on `Default-Services-Monitor` (usually $100 and 40%, too high for
a lab account) is left alone; this adds a second one. An account can have only
one AWS services monitor: if `deploy.sh` finds none, it says so, and
`./deploy.sh CreateAnomalyMonitor=true` creates one.

## Test it

```bash
fn() { aws cloudformation describe-stacks --profile admin --region us-east-1 \
  --stack-name lab-cost-guardrails --output text \
  --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue"; }

# Report without stopping anything (emails only if something is billing):
aws lambda invoke --profile admin --region us-east-1 \
  --function-name "$(fn ReportFunctionName)" \
  --cli-binary-format raw-in-base64-out --payload '{"stop": false, "label": "test"}' \
  /dev/stdout

# What the deletion pass would delete, without deleting:
aws lambda invoke --profile admin --region us-east-1 \
  --function-name "$(fn DeleteFunctionName)" \
  --cli-binary-format raw-in-base64-out --payload '{"dry_run": true}' \
  /dev/stdout
```

With no lab running, both return an empty list and send no email. The best
test is the next lab: before clean-up, run both and check the emails list
the lab's resources as *lab-tagged*.

## Day to day

| Situation | Do this |
| --- | --- |
| A lab will run past 05:00 ET | Pause deletion: `./deploy.sh DeletionState=DISABLED`. After clean-up: `./deploy.sh DeletionState=ENABLED` |
| Keep one instance running overnight | Tag it `keep-running=true` |
| Something was deleted overnight | Run `tfp -destroy` + `tfa` in that lab; Terraform skips what's already gone. Console runbooks recreate the rest |
| A deletion failed (email says FAILED) | Usually a dependency or a missing tag; fix by hand, the next night retries |
| See past runs | CloudWatch log groups of the two functions (14-day retention) |

## Update and remove

Update: edit the template, run `./deploy.sh` again. Parameters you don't pass
keep their current values (so after `DeletionState=DISABLED`, pass
`DeletionState=ENABLED` explicitly to turn deletion back on). Remove:

```bash
aws cloudformation delete-stack --profile admin --region us-east-1 --stack-name lab-cost-guardrails
aws cloudformation wait stack-delete-complete --profile admin --region us-east-1 --stack-name lab-cost-guardrails
```

## Cost

Effectively free: four Lambda runs a night of a few seconds each, four
schedules (free tier: 14 million invocations a month), small log groups and a
few emails.
