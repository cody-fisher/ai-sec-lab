# us-west-2: the Global Accelerator failover target (step 7) only. Not the exam
# subject, so the ALB, target group and listener are all Terraform here.

data "aws_availability_zones" "west" {
  provider = aws.west
  state    = "available"
}

data "aws_ssm_parameter" "al2023_west" {
  provider = aws.west
  name     = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  west_azs         = slice(data.aws_availability_zones.west.names, 0, 2)
  west_vpc_cidr    = "10.41.0.0/16"
  west_public_cidr = { for i, az in local.west_azs : az => cidrsubnet(local.west_vpc_cidr, 8, i + 1) }
}

#trivy:ignore:AWS-0178 Flow Logs need a service role the lab role can't create (ADR 0007); not part of this lab.
resource "aws_vpc" "west" {
  provider = aws.west

  cidr_block           = local.west_vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "lab4-west-vpc" }
}

resource "aws_internet_gateway" "west" {
  provider = aws.west

  vpc_id = aws_vpc.west.id

  tags = { Name = "lab4-west-igw" }
}

resource "aws_subnet" "west_public" {
  provider = aws.west
  for_each = local.west_public_cidr

  vpc_id            = aws_vpc.west.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = { Name = "lab4-west-public-${substr(each.key, -1, 1)}" }
}

resource "aws_route_table" "west_public" {
  provider = aws.west

  vpc_id = aws_vpc.west.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.west.id
  }

  tags = { Name = "lab4-west-public" }
}

resource "aws_route_table_association" "west_public" {
  provider = aws.west
  for_each = aws_subnet.west_public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.west_public.id
}

# --- Security groups ------------------------------------------------------------

resource "aws_security_group" "west_alb" {
  provider = aws.west

  name        = "lab4-west-alb"
  description = "us-west-2 ALB: HTTP in from anywhere, HTTP to the web instance"
  vpc_id      = aws_vpc.west.id

  tags = { Name = "lab4-west-alb" }
}

# Why: Global Accelerator preserves the client IP for ALB endpoints, so the
# source is the internet, not a GA range.
resource "aws_vpc_security_group_ingress_rule" "west_alb_http" {
  provider = aws.west

  security_group_id = aws_security_group.west_alb.id
  description       = "HTTP from anywhere (Global Accelerator keeps client IPs)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  #trivy:ignore:AWS-0107 Public lab ALB behind Global Accelerator; serves a hostname echo only.
  cidr_ipv4 = "0.0.0.0/0"
}

# Why: requests and health checks to the web instance only.
resource "aws_vpc_security_group_egress_rule" "west_alb_to_web" {
  provider = aws.west

  security_group_id            = aws_security_group.west_alb.id
  description                  = "HTTP to the web instance (requests and health checks)"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.west_web.id
}

resource "aws_security_group" "west_web" {
  provider = aws.west

  name        = "lab4-west-web"
  description = "Web instance: HTTP from the ALB only, HTTPS out for SSM and dnf"
  vpc_id      = aws_vpc.west.id

  tags = { Name = "lab4-west-web" }
}

# Why: only the ALB talks to the web server.
resource "aws_vpc_security_group_ingress_rule" "west_web_http_from_alb" {
  provider = aws.west

  security_group_id            = aws_security_group.west_web.id
  description                  = "HTTP from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.west_alb.id
}

# Why: SSM Session Manager and dnf.
resource "aws_vpc_security_group_egress_rule" "west_web_https" {
  provider = aws.west

  security_group_id = aws_security_group.west_web.id
  description       = "HTTPS for SSM and dnf"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  #trivy:ignore:AWS-0104 SSM and repo endpoints have no fixed IPs; VPC endpoints would cost more than the lab.
  cidr_ipv4 = "0.0.0.0/0"
}

# --- Web instance -------------------------------------------------------------

resource "aws_instance" "west_web" {
  provider = aws.west

  ami                         = data.aws_ssm_parameter.al2023_west.insecure_value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.west_public[local.west_azs[0]].id
  vpc_security_group_ids      = [aws_security_group.west_web.id]
  iam_instance_profile        = aws_iam_instance_profile.instance.name # IAM is global
  associate_public_ip_address = true                                   # SSM and dnf without a NAT

  user_data = templatefile("${path.module}/web/user-data.sh.tftpl", {
    name          = "lab4-west-web"
    region        = var.west_region
    server_py_b64 = base64encode(file("${path.module}/web/server.py"))
  })

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab4-west-web" }

  depends_on = [aws_route_table_association.west_public]

  lifecycle {
    ignore_changes = [ami, user_data]
  }
}

# --- ALB --------------------------------------------------------------------------

#trivy:ignore:AWS-0053 Public on purpose: it's a Global Accelerator endpoint.
resource "aws_lb" "west" {
  provider = aws.west

  name                       = "lab4-west-alb"
  load_balancer_type         = "application"
  internal                   = false
  subnets                    = [for s in aws_subnet.west_public : s.id]
  security_groups            = [aws_security_group.west_alb.id]
  drop_invalid_header_fields = true
  enable_deletion_protection = false # same-day lab: destroy must work

  tags = { Name = "lab4-west-alb" }
}

resource "aws_lb_target_group" "west_web" {
  provider = aws.west

  name                 = "lab4-west-tg-web"
  port                 = 80
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = aws_vpc.west.id
  deregistration_delay = 10 # quick destroy; draining is tested in us-east-1

  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 10
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = { Name = "lab4-west-tg-web" }
}

resource "aws_lb_target_group_attachment" "west_web" {
  provider = aws.west

  target_group_arn = aws_lb_target_group.west_web.arn
  target_id        = aws_instance.west_web.id
  port             = 80
}

#trivy:ignore:AWS-0054 HTTP only: no domain or certificate in this lab, and it serves a hostname echo.
resource "aws_lb_listener" "west_http" {
  provider = aws.west

  load_balancer_arn = aws_lb.west.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.west_web.arn
  }

  tags = { Name = "lab4-west-http" }
}
