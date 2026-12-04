output "vpc_id" {
  description = "Console: ALB and target groups VPC; Route 53 private hosted zone association."
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "Console: ALB subnets (both)."
  value       = [for s in aws_subnet.public : s.id]
}

output "alb_sg_id" {
  description = "Console: the ALB's security group (remove the default SG)."
  value       = aws_security_group.alb.id
}

output "web_instance_ids" {
  description = "Console: one per target group (lab4-tg-web-1, lab4-tg-web-2). Also for ssm start-session."
  value       = { for k, i in aws_instance.web : k => i.id }
}

output "web_private_ips" {
  description = "Console: Route 53 weighted records in step 8."
  value       = { for k, i in aws_instance.web : k => i.private_ip }
}

output "bad_origin_public_dns" {
  description = "Console: CloudFront second origin (HTTPS only). Changes if the instance is stopped and started."
  value       = aws_instance.bad_origin.public_dns
}

output "bad_origin_instance_id" {
  description = "For ssm start-session (check nginx and the cert)."
  value       = aws_instance.bad_origin.id
}

output "bucket_name" {
  description = "Console: CloudFront S3 origin (pick it from the list), and where the OAC policy goes."
  value       = aws_s3_bucket.private.id
}

output "cloudfront_prefix_list_id" {
  description = "For reference: the CloudFront origin-facing managed prefix list (lock_alb_sg, bad origin SG)."
  value       = data.aws_ec2_managed_prefix_list.cloudfront.id
}

output "west_alb_arn" {
  description = "Console: Global Accelerator us-west-2 endpoint group, endpoint."
  value       = aws_lb.west.arn
}

output "west_alb_dns_name" {
  description = "Direct test of the us-west-2 stack."
  value       = aws_lb.west.dns_name
}

output "west_web_instance_id" {
  description = "For ssm start-session --region us-west-2."
  value       = aws_instance.west_web.id
}
