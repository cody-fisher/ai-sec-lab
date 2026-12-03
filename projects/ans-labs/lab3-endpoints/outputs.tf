output "vpc_a_id" {
  description = "Console: NAT gateway VPC, Flow Logs, S3 gateway + interface endpoints, peering requester."
  value       = aws_vpc.a.id
}

output "vpc_a_cidr" {
  description = "The /20 IPAM allocated to A. Console: route in B's table, peering check."
  value       = aws_vpc.a.cidr_block
}

output "vpc_b_id" {
  description = "Console: peering accepter, Flow Logs (optional)."
  value       = aws_vpc.b.id
}

output "vpc_b_cidr" {
  description = "The /20 IPAM allocated to B. Console: route in A's table, S3 interface endpoint SG source."
  value       = aws_vpc.b.cidr_block
}

output "a_public_subnet_id" {
  description = "Console: NAT gateway subnet."
  value       = aws_subnet.a_public.id
}

output "a_private_subnet_id" {
  description = "Console: S3 interface endpoint subnet."
  value       = aws_subnet.a_private.id
}

output "a_private_route_table_id" {
  description = "Console: 0.0.0.0/0 -> NAT, S3 gateway endpoint association, B's CIDR -> peering."
  value       = aws_route_table.a_private.id
}

output "b_private_route_table_id" {
  description = "Console: A's CIDR -> peering."
  value       = aws_route_table.b_private.id
}

output "a_internet_gateway_id" {
  description = "Console: Reachability Analyzer destination."
  value       = aws_internet_gateway.a.id
}

output "instance_a_id" {
  description = "For: aws ssm start-session --target <id>. Reachability Analyzer source."
  value       = aws_instance.a.id
}

output "instance_a_private_ip" {
  description = "Find instance A in Flow Logs (pkt-srcaddr behind the NAT)."
  value       = aws_instance.a.private_ip
}

output "instance_b_id" {
  description = "For: aws ssm start-session --target <id>"
  value       = aws_instance.b.id
}

output "instance_b_private_ip" {
  description = "Find instance B in A's Flow Logs (peering traffic to the S3 interface endpoint)."
  value       = aws_instance.b.private_ip
}

output "bucket_name" {
  description = "The lab bucket (test object: test.txt). tests.md uses it as $BUCKET."
  value       = aws_s3_bucket.lab.id
}

output "flow_log_group" {
  description = "Console: Flow Logs destination log group."
  value       = aws_cloudwatch_log_group.flow_logs.name
}

output "flow_log_group_arn" {
  description = "Console: resource in the Flow Logs role's permissions policy."
  value       = aws_cloudwatch_log_group.flow_logs.arn
}
