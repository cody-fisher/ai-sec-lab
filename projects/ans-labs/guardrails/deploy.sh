#!/usr/bin/env bash
# Deploy (or update) the lab-cost-guardrails stack with its email addresses
# taken from the account's alternate contacts (Account settings), so no
# address is typed in or committed:
#   OPERATIONS contact -> NotificationEmail (nightly reports, deletion results)
#   BILLING contact    -> AnomalyEmail (Cost Anomaly Detection)
# and AWS's Default-Services-Monitor, if present, as the anomaly monitor.
#
# Run it yourself with the admin profile (ADR 0011):
#   ./deploy.sh                          deploy / update
#   ./deploy.sh DeletionState=DISABLED   extra Key=Value overrides go last
#   ADMIN_PROFILE=other ./deploy.sh      a profile other than "admin"
#
# Contacts are read at deploy time: after changing one in Account settings,
# run this again.
set -euo pipefail

PROFILE=${ADMIN_PROFILE:-admin}
REGION=us-east-1
STACK=lab-cost-guardrails
cd "$(dirname "$0")"

aws_() { aws --profile "$PROFILE" --region "$REGION" "$@"; }

contact() {   # contact <OPERATIONS|BILLING|SECURITY>: that contact's email
  local out
  if ! out=$(aws_ account get-alternate-contact --alternate-contact-type "$1" \
      --query AlternateContact.EmailAddress --output text 2>&1); then
    echo "deploy: couldn't read the $1 alternate contact (set it in Account settings):" >&2
    echo "  $out" >&2
    return 1
  fi
  echo "$out"
}

ops=$(contact OPERATIONS)
billing=$(contact BILLING)
monitor=$(aws_ ce get-anomaly-monitors --output text \
  --query "AnomalyMonitors[?MonitorName=='Default-Services-Monitor'].MonitorArn | [0]")
[[ $monitor == None ]] && monitor=""

overrides=("NotificationEmail=$ops" "AnomalyEmail=$billing")
[[ -n $monitor ]] && overrides+=("ExistingAnomalyMonitorArn=$monitor")
overrides+=("$@")

echo "Stack:   $STACK ($REGION, profile $PROFILE)"
echo "Reports: $ops  (OPERATIONS contact)"
echo "Anomaly: $billing  (BILLING contact)"
echo "Monitor: ${monitor:-none found; pass CreateAnomalyMonitor=true to create one}"
(( $# )) && echo "Extra:   $*"
read -rp "Deploy? [y/N] " ans
[[ $ans == [yY] ]] || { echo "Not deployed."; exit 0; }

aws_ cloudformation deploy \
  --stack-name "$STACK" \
  --template-file cost-guardrails.yaml \
  --capabilities CAPABILITY_IAM \
  --no-fail-on-empty-changeset \
  --parameter-overrides "${overrides[@]}"

echo
echo "First deploy? Confirm the SNS subscription email sent to $ops."
