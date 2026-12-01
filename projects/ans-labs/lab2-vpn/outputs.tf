output "router_eip" {
  description = "Customer gateway IP address (console: Create customer gateway)."
  value       = aws_eip.router.public_ip
}

output "router_private_ip" {
  description = "Router's private IP. Used as the ping source and as left= in strongSwan."
  value       = aws_instance.router.private_ip
}

output "router_instance_id" {
  description = "For: aws ssm start-session --target <id>"
  value       = aws_instance.router.id
}

output "cloud_instance_private_ip" {
  description = "Ping target in the cloud VPC."
  value       = aws_instance.cloud_target.private_ip
}

output "cloud_vpc_id" {
  description = "Console: TGW VPC attachment."
  value       = aws_vpc.cloud.id
}

output "onprem_vpc_id" {
  description = "For reference (not attached to the TGW)."
  value       = aws_vpc.onprem.id
}

output "cloud_subnet_id" {
  description = "Console: subnet for the TGW VPC attachment."
  value       = aws_subnet.cloud_private.id
}

output "cloud_route_table_id" {
  description = "Console: add 172.16.0.0/16 -> TGW here."
  value       = aws_route_table.cloud_private.id
}

output "vpn_tunnel_log_group" {
  description = "Console: VPN wizard, each tunnel's activity log destination."
  value       = aws_cloudwatch_log_group.vpn_tunnels.name
}
