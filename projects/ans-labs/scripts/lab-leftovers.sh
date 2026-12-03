#!/usr/bin/env bash
# lab-leftovers: list anything from the ANS labs that is still running (and
# billing) after clean-up. Run it after `terraform destroy` and before you stop
# for the day.
#
# Checks us-east-1 and us-west-2 (the lab role's Regions) and the global
# services the later labs use. Console-built resources (TGW, VPN, customer
# gateway, NAT, peering, IPAM, Flow Logs) may carry no Project tag, so it
# lists those by type as well as by tag.
#
# Usage (your own shell; read-only calls, no changes):
#   AWS_PROFILE=ans-lab projects/ans-labs/scripts/lab-leftovers.sh
#
# Exit: 0 nothing found, 1 leftovers found, 2 some checks failed (see "??"),
#       3 only the tagging API lists something.
# The per-type checks skip deleted/deleting/terminated resources. The tagging
# API doesn't filter by state and keeps listing deleted resources for a while
# (often up to an hour), so a tag-only hit right after clean-up is usually
# stale: confirm with a describe call or run this again later.
set -uo pipefail

REGIONS=(us-east-1 us-west-2)
found=0 errors=0 tagged=0

command -v aws >/dev/null || { echo "lab-leftovers: aws CLI not found" >&2; exit 2; }

check() {   # check <label> <aws args...>   (text output, one row per resource)
            # A hit sets $found, or the variable named by CHECK_VAR.
  local label=$1 out hit=${CHECK_VAR:-found}
  shift
  if ! out=$(aws "$@" --output text 2>&1); then
    echo "?? $label: ${out%%$'\n'*}"
    errors=1
    return
  fi
  out=$(grep -v -e '^None$' -e '^[[:space:]]*$' <<<"$out" || true)
  [[ -z $out ]] && return
  printf -v "$hit" 1
  echo "== $label"
  column -t -s $'\t' <<<"$out" | sed 's/^/   /'
}

if ! who=$(aws sts get-caller-identity --query Arn --output text 2>&1); then
  echo "lab-leftovers: no usable AWS credentials (AWS_PROFILE=${AWS_PROFILE:-unset}): $who" >&2
  exit 2
fi
echo "identity: $who"
echo

for r in "${REGIONS[@]}"; do
  echo "### $r"
  check "$r instances (not terminated)" ec2 describe-instances --region "$r" \
    --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].[InstanceId,InstanceType,State.Name,Tags[?Key==`Name`]|[0].Value]'
  check "$r Elastic IPs" ec2 describe-addresses --region "$r" \
    --query 'Addresses[].[AllocationId,PublicIp,InstanceId||`unattached`,Tags[?Key==`Name`]|[0].Value]'
  check "$r NAT gateways" ec2 describe-nat-gateways --region "$r" \
    --query "NatGateways[?State!='deleted' && State!='deleting'].[NatGatewayId,State,VpcId]"
  check "$r transit gateways" ec2 describe-transit-gateways --region "$r" \
    --query "TransitGateways[?State!='deleted' && State!='deleting'].[TransitGatewayId,State,Options.AmazonSideAsn]"
  check "$r TGW attachments" ec2 describe-transit-gateway-attachments --region "$r" \
    --query "TransitGatewayAttachments[?State!='deleted' && State!='deleting'].[TransitGatewayAttachmentId,ResourceType,ResourceId,State]"
  check "$r VPN connections" ec2 describe-vpn-connections --region "$r" \
    --query "VpnConnections[?State!='deleted' && State!='deleting'].[VpnConnectionId,State,TransitGatewayId||VpnGatewayId]"
  check "$r customer gateways" ec2 describe-customer-gateways --region "$r" \
    --query "CustomerGateways[?State!='deleted' && State!='deleting'].[CustomerGatewayId,IpAddress,BgpAsn,State]"
  check "$r virtual private gateways" ec2 describe-vpn-gateways --region "$r" \
    --query "VpnGateways[?State!='deleted' && State!='deleting'].[VpnGatewayId,State]"
  check "$r VPC endpoints" ec2 describe-vpc-endpoints --region "$r" \
    --query "VpcEndpoints[?State!='deleted' && State!='deleting'].[VpcEndpointId,VpcEndpointType,ServiceName]"
  check "$r VPC peering connections" ec2 describe-vpc-peering-connections --region "$r" \
    --query "VpcPeeringConnections[?!contains(['deleted','deleting','rejected','failed','expired'], Status.Code)].[VpcPeeringConnectionId,Status.Code,RequesterVpcInfo.VpcId,AccepterVpcInfo.VpcId]"
  check "$r flow logs" ec2 describe-flow-logs --region "$r" \
    --query 'FlowLogs[].[FlowLogId,ResourceId,LogDestinationType,LogGroupName||LogDestination]'
  check "$r IPAMs (Advanced tier bills per active IP)" ec2 describe-ipams --region "$r" \
    --query "Ipams[?!contains(['delete-complete','delete-in-progress'], State)].[IpamId,Tier,State]"
  check "$r Reachability Analyzer paths" ec2 describe-network-insights-paths --region "$r" \
    --query 'NetworkInsightsPaths[].[NetworkInsightsPathId,Source,Destination]'
  check "$r load balancers" elbv2 describe-load-balancers --region "$r" \
    --query 'LoadBalancers[].[LoadBalancerName,Type,State.Code]'
  check "$r target groups" elbv2 describe-target-groups --region "$r" \
    --query 'TargetGroups[].[TargetGroupName,Protocol,Port]'
  check "$r WAF web ACLs (regional)" wafv2 list-web-acls --scope REGIONAL --region "$r" \
    --query 'WebACLs[].[Name,Id]'
  check "$r Firehose streams" firehose list-delivery-streams --region "$r" \
    --query 'DeliveryStreamNames[]'
  check "$r non-default VPCs" ec2 describe-vpcs --region "$r" \
    --query 'Vpcs[?IsDefault==`false`].[VpcId,CidrBlock,Tags[?Key==`Name`]|[0].Value]'
  CHECK_VAR=tagged check "$r anything tagged Project=ans-labs (tagging API; can include recently deleted)" \
    resourcegroupstaggingapi get-resources --region "$r" \
    --tag-filters Key=Project,Values=ans-labs --query 'ResourceTagMappingList[].[ResourceARN]'
  echo
done

echo "### global"
check "CloudFront distributions" cloudfront list-distributions \
  --query 'DistributionList.Items[].[Id,DomainName,Status,Enabled]'
check "Global Accelerator accelerators" globalaccelerator list-accelerators --region us-west-2 \
  --query 'Accelerators[].[Name,Status,Enabled]'
check "Route 53 hosted zones" route53 list-hosted-zones \
  --query 'HostedZones[].[Name,Id,Config.PrivateZone]'
check "WAF web ACLs (CloudFront scope)" wafv2 list-web-acls --scope CLOUDFRONT --region us-east-1 \
  --query 'WebACLs[].[Name,Id]'
check "S3 buckets from the labs (ans-lab*, aws-waf-logs-*)" s3api list-buckets \
  --query "Buckets[?starts_with(Name, 'ans-lab') || starts_with(Name, 'aws-waf-logs-')].[Name,CreationDate]"
echo

if (( found )); then
  echo "Leftovers found: delete them (console resources first), then run this again."
  exit 1
elif (( errors )); then
  echo "Nothing found, but some checks failed (??), so this isn't a full all-clear."
  exit 2
elif (( tagged )); then
  echo "Per-type checks are clean; only the tagging API lists resources. If you just"
  echo "deleted them, that's its lag: confirm one with a describe call, or run this"
  echo "again in an hour. Anything still listed then is a real leftover of a type"
  echo "not checked above."
  exit 3
fi
echo "All clear: nothing from the labs is running in ${REGIONS[*]} or globally."
