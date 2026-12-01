# VPC "cloud": the AWS side. The TGW, its attachment and the 172.16.0.0/16 -> TGW
# route are console steps (see README.md), so nothing here references a TGW.

#trivy:ignore:AWS-0178 Flow Logs need a service role the lab role can't create (ADR 0007); console step if wanted.
resource "aws_vpc" "cloud" {
  cidr_block           = local.cloud_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "lab2-cloud" }
}

resource "aws_subnet" "cloud_private" {
  vpc_id                  = aws_vpc.cloud.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = local.az
  map_public_ip_on_launch = false

  tags = { Name = "lab2-cloud-private" }
}

# Own route table with only the local route. You add 172.16.0.0/16 -> TGW in the console.
resource "aws_route_table" "cloud_private" {
  vpc_id = aws_vpc.cloud.id

  tags = { Name = "lab2-cloud-private" }
}

resource "aws_route_table_association" "cloud_private" {
  subnet_id      = aws_subnet.cloud_private.id
  route_table_id = aws_route_table.cloud_private.id
}

resource "aws_security_group" "cloud_target" {
  name        = "lab2-cloud-target"
  description = "Ping target: ICMP from onprem only"
  vpc_id      = aws_vpc.cloud.id

  # No egress rules: Terraform removes the default allow-all. Echo replies still
  # go out because security groups are stateful.
  tags = { Name = "lab2-cloud-target" }
}

# Why: the whole lab is "can onprem ping cloud, and over which tunnel".
resource "aws_vpc_security_group_ingress_rule" "cloud_icmp_from_onprem" {
  security_group_id = aws_security_group.cloud_target.id
  description       = "ICMP from onprem over the VPN"
  ip_protocol       = "icmp"
  from_port         = -1
  to_port           = -1
  cidr_ipv4         = local.onprem_cidr
}

# Ping target only: no instance profile, no SSM, no public IP.
resource "aws_instance" "cloud_target" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.cloud_private.id
  vpc_security_group_ids = [aws_security_group.cloud_target.id]

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab2-cloud-target" }

  lifecycle {
    # A new AMI in SSM shouldn't replace the instance mid-lab.
    ignore_changes = [ami]
  }
}
