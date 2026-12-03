#!/usr/bin/env bash
# Plan summary for the ANS labs: the generic tfplan-summary (dotfiles,
# 48-tfplan.sh) with the lab's Name prefix, then every change grouped by
# Region, then checks for the ans-labs rules in ../CLAUDE.md and ADR 0007
# that only make sense in this repo.
#
# Usage (from a lab folder, e.g. projects/ans-labs/lab2-vpn):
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

json=$(terraform show -json "$plan")

# Shared jq definitions: which Region each change lands in.
#   provider_region: a provider block's region, resolved through var.* if it
#     references a variable ("?" if it can't be resolved).
#   change_region: the resource's own region attribute (AWS provider 6 sets
#     one on regional resources), else its provider's region. Global services
#     (IAM, CloudFront, Route 53 zones and records, Global Accelerator) report
#     "global". Resources inside modules report "?" (labs don't use modules).
# shellcheck disable=SC2016  # $vars are jq variables, not shell
jq_defs='
  def provider_region($root; $key):
    ($root.configuration.provider_config[$key].expressions.region // null) as $e
    | if $e == null then "?"
      elif ($e.constant_value | type) == "string" then $e.constant_value
      elif ($e.references // []) | length > 0 then
        ($e.references[0] | sub("^var\\."; "")) as $v
        | ($root.variables[$v].value // "?")
      else "?" end;
  def provider_keys($root):
    ($root.configuration.root_module.resources // [])
    | map({key: "\(.mode).\(.type).\(.name)", value: (.provider_config_key // "aws")})
    | from_entries;
  def is_global:
    (.type | test("^aws_(iam|cloudfront|globalaccelerator|organizations|budgets)_"))
    or ((.type | startswith("aws_route53_")) and (.type | contains("resolver") | not));
  def change_region($root; $keys):
    if is_global then "global"
    elif .module_address then "?"
    elif ((.change.after // {}).region | type) == "string" then .change.after.region
    else provider_region($root; $keys["\(.mode).\(.type).\(.name)"] // "aws")
    end;
  def symbol:
    .change.actions
    | if . == ["create"] then "+"
      elif . == ["delete"] then "-"
      elif . == ["update"] then "~"
      else "-/+" end;
  def display_name:
    (.change.after // .change.before // {}) as $a
    | ($a.tags.Name // $a.tags_all.Name // $a.name // $a.bucket // .index // .name)
    | tostring;
'

echo
echo "== by Region =="
jq -r "$jq_defs"'
  . as $root
  | provider_keys($root) as $keys
  | [.resource_changes[]?
     | select(.change.actions != ["no-op"] and .change.actions != ["read"])
     | . + {region: change_region($root; $keys), sym: symbol, lbl: display_name}]
  | if length == 0 then "no changes"
    else
      group_by(.region)[]
      | (group_by(.sym) | map("\(.[0].sym)\(length)") | join(" ")) as $counts
      | "\(.[0].region)  \(length) (\($counts))",
        (sort_by(.type, .lbl)[] | "  \(.sym) \(.type | .[0:40] | . + (" " * (40 - length))) \(.lbl)")
    end
' <<< "$json"

echo
echo "== ans-labs rules (ADR 0007) =="
jq -r "$jq_defs"'
  . as $root
  | [.resource_changes[]? | select(.change.actions != ["no-op"] and .change.actions != ["read"])] as $rc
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
        | .key as $k | provider_region($root; $k) as $r
        | select($r != "us-east-1" and $r != "us-west-2")
        | "!! provider \($k) region \($r) is outside the lab role (us-east-1/us-west-2)" ),
      ( $rc[] | select(.module_address)
        | "!! \(.address) is in a module: its Region could not be checked" ) ]
  | if length == 0 then "ok: IAM paths, policies, provider blocks, every provider Region" else .[] end
' <<< "$json"
