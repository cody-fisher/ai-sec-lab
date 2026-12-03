# VPC A: public subnet (IGW, for the console NAT gateway) and a private subnet
# with the test instance. NAT gateway, 0.0.0.0/0 -> NAT, the S3 gateway
# endpoint, the S3 interface endpoint, peering routes and Flow Logs are all
# console steps (README.md), so nothing here references them.

#trivy:ignore:AWS-0178 Flow Logs are a console step in this lab (README step 2).
resource "aws_vpc" "a" {
  ipv4_ipam_pool_id    = var.ipam_pool_id
  ipv4_netmask_length  = 20
  enable_dns_support   = true # needed for interface endpoint private DNS
  enable_dns_hostnames = true # needed for interface endpoint private DNS

  tags = { Name = "lab3-a" }
}

resource "aws_internet_gateway" "a" {
  vpc_id = aws_vpc.a.id

  tags = { Name = "lab3-a" }
}

resource "aws_subnet" "a_public" {
  vpc_id                  = aws_vpc.a.id
  cidr_block              = local.a_public_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = false # only the NAT gateway lives here, with its own EIP

  tags = { Name = "lab3-a-public" }
}

resource "aws_route_table" "a_public" {
  vpc_id = aws_vpc.a.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.a.id
  }

  tags = { Name = "lab3-a-public" }
}

resource "aws_route_table_association" "a_public" {
  subnet_id      = aws_subnet.a_public.id
  route_table_id = aws_route_table.a_public.id
}

resource "aws_subnet" "a_private" {
  vpc_id                  = aws_vpc.a.id
  cidr_block              = local.a_private_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = false

  tags = { Name = "lab3-a-private" }
}

# Only the local route. You add 0.0.0.0/0 -> NAT, the S3 gateway endpoint and
# B's CIDR -> peering in the console. No inline routes here, so Terraform
# leaves console-added routes alone.
resource "aws_route_table" "a_private" {
  vpc_id = aws_vpc.a.id

  tags = { Name = "lab3-a-private" }
}

resource "aws_route_table_association" "a_private" {
  subnet_id      = aws_subnet.a_private.id
  route_table_id = aws_route_table.a_private.id
}

resource "aws_security_group" "a_instance" {
  name        = "lab3-a-instance"
  description = "Test instance A: no inbound, HTTPS out"
  vpc_id      = aws_vpc.a.id

  # No ingress: Session Manager is outbound-only from the agent.
  tags = { Name = "lab3-a-instance" }
}

# Why: SSM (via the endpoints) and S3. S3 is reached on public IPs through the
# NAT or the gateway endpoint, so the destination can't be narrower than
# 0.0.0.0/0. The route table decides the path, which is the point of the lab.
resource "aws_vpc_security_group_egress_rule" "a_instance_https" {
  security_group_id = aws_security_group.a_instance.id
  description       = "HTTPS to SSM endpoints and S3"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  #trivy:ignore:AWS-0104 S3 public IPs have no fixed range here (NAT and gateway endpoint paths); routing is what's under test.
  cidr_ipv4 = "0.0.0.0/0"
}

resource "aws_instance" "a" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.a_private.id
  vpc_security_group_ids = [aws_security_group.a_instance.id]
  iam_instance_profile   = aws_iam_instance_profile.instance.name

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab3-a-instance" }

  # The agent registers once at boot; without the endpoints (or a NAT) it
  # retries slowly. Harmless when var.vpc_a_ssm_endpoints is false.
  depends_on = [aws_vpc_endpoint.ssm]

  lifecycle {
    # A new AMI in SSM shouldn't replace the instance mid-lab.
    ignore_changes = [ami]
  }
}
