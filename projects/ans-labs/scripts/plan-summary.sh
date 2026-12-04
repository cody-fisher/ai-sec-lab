#!/usr/bin/env bash
# Plan summary for the ANS labs: the generic tfplan-summary (dotfiles,
# 48-tfplan.sh: totals, one table per Region, checks) with the lab's Name
# prefix, then checks for the ans-labs rules in ../CLAUDE.md and ADR 0007
# that only make sense in this repo.
#
# Usage (from a lab folder, e.g. projects/ans-labs/lab2-vpn):
#   tfp                                     # runs this script (../.tf-plan-summary)
#   ../scripts/plan-summary.sh              # newest *.tfplan in the current dir
#   ../scripts/plan-summary.sh lab2.tfplan
#
# Runs `terraform show -json`: reads the plan only, no AWS credentials needed.
set -euo pipefail

die() { echo "plan-summary: $*" >&2; exit 1; }

TFPLAN_LIB=${TFPLAN_LIB:-$HOME/.bashrc.d/48-tfplan.sh}
[[ -r $TFPLAN_LIB ]] || die "needs tfplan-summary from dotfiles ($TFPLAN_LIB not found; set TFPLAN_LIB)"
# shellcheck source=/dev/null
source "$TFPLAN_LIB"

plan=${1:-$(ls -t ./*.tfplan 2>/dev/null | head -n1 || true)}
[[ -n $plan && -f $plan ]] || die "no plan file (pass one, or run where a *.tfplan is)"

# Lab folder "lab2-vpn" -> Name prefix "lab2-".
lab=${PWD##*/}
tfplan-summary -p "${lab%%-*}-" "$plan"

echo
echo "== ans-labs rules (ADR 0007) =="
# shellcheck disable=SC2016  # $vars are jq variables, not shell
terraform show -json "$plan" | jq -r '
  . as $root
  | def provider_region($key):
      ($root.configuration.provider_config[$key].expressions.region // null) as $e
      | if $e == null then "?"
        elif ($e.constant_value | type) == "string" then $e.constant_value
        elif ($e.references // []) | length > 0 then
          ($root.variables[($e.references[0] | sub("^var\\."; ""))].value // "?")
        else "?" end;
  # Only creates and updates: a delete has no "after" values, and removing
  # something cannot break these rules.
  [.resource_changes[]? | select(.change.actions | index("create") or index("update"))] as $rc
  | [ ( $rc[] | select(.type == "aws_iam_role" or .type == "aws_iam_instance_profile")
        | select(.change.after.path != "/ans-lab/")
        | "!! IAM path is not /ans-lab/: \(.address)" ),
      ( $rc[] | select(.type == "aws_iam_role_policy" or .type == "aws_iam_policy")
        | "!! inline/customer managed policy, the lab role cannot create it: \(.address)" ),
      ( $rc[] | select(.type == "aws_iam_role_policy_attachment")
        | select(.change.after.policy_arn as $p
                 | ["arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore",
                    "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess"] | index($p) | not)
        | "!! policy the lab role cannot attach: \(.address) = \(.change.after.policy_arn)" ),
      ( .configuration.provider_config // {} | to_entries[]
        | select(.value.name == "aws")
        | (.value.expressions // {} | keys - ["region", "default_tags"])[]
        | "!! provider block sets \(.) (only region and default_tags are allowed)" ),
      ( .configuration.provider_config // {} | to_entries[]
        | select(.value.name == "aws")
        | .key as $k | provider_region($k) as $r
        | select($r != "us-east-1" and $r != "us-west-2")
        | "!! provider \($k) region \($r) is outside the lab role (us-east-1/us-west-2)" ),
      ( $rc[] | select(.module_address)
        | "!! \(.address) is in a module: its Region could not be checked" ) ]
  | if length == 0 then "ok: IAM paths, policies, provider blocks, every provider Region" else .[] end
'
