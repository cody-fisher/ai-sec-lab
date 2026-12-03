# VPC B: one private subnet, no IGW, no NAT. Its only ways out are the
# Session Manager endpoints (endpoints.tf) and, later, the console peering to
# VPC A.

#trivy:ignore:AWS-0178 Flow Logs are a console step in this lab (README step 2).
resource "aws_vpc" "b" {
  ipv4_ipam_pool_id    = var.ipam_pool_id
  ipv4_netmask_length  = 20
  enable_dns_support   = true # needed for interface endpoint private DNS
  enable_dns_hostnames = true # needed for interface endpoint private DNS

  tags = { Name = "lab3-b" }

  # Two allocations from one pool at once can race; take them one at a time.
  depends_on = [aws_vpc.a]
}

resource "aws_subnet" "b_private" {
  vpc_id                  = aws_vpc.b.id
  cidr_block              = local.b_private_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = false

  tags = { Name = "lab3-b-private" }
}

# Only the local route. You add A's CIDR -> peering in the console.
resource "aws_route_table" "b_private" {
  vpc_id = aws_vpc.b.id

  tags = { Name = "lab3-b-private" }
}

resource "aws_route_table_association" "b_private" {
  subnet_id      = aws_subnet.b_private.id
  route_table_id = aws_route_table.b_private.id
}

resource "aws_security_group" "b_instance" {
  name        = "lab3-b-instance"
  description = "Test instance B: no inbound, HTTPS out"
  vpc_id      = aws_vpc.b.id

  # No ingress: Session Manager is outbound-only from the agent.
  tags = { Name = "lab3-b-instance" }
}

# Why: SSM endpoints in B, A's S3 interface endpoint over the peering, and the
# "default S3 endpoint" test. That test must fail because of routing (no path
# to S3's public IPs), not because the SG blocked it, so this stays 0.0.0.0/0.
resource "aws_vpc_security_group_egress_rule" "b_instance_https" {
  security_group_id = aws_security_group.b_instance.id
  description       = "HTTPS to SSM endpoints and S3 (routing decides the path)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  #trivy:ignore:AWS-0104 VPC B has no internet path; a narrower rule would hide what the routing test shows.
  cidr_ipv4 = "0.0.0.0/0"
}

resource "aws_instance" "b" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.b_private.id
  vpc_security_group_ids = [aws_security_group.b_instance.id]
  iam_instance_profile   = aws_iam_instance_profile.instance.name

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab3-b-instance" }

  # The agent registers once at boot; without the endpoints it retries slowly.
  depends_on = [aws_vpc_endpoint.ssm]

  lifecycle {
    # A new AMI in SSM shouldn't replace the instance mid-lab.
    ignore_changes = [ami]
  }
}
