# us-east-1 scaffolding: VPC, web instances, bad origin, ALB security group,
# private bucket. The ALB itself, its target groups and rules, CloudFront, WAF,
# Global Accelerator and Route 53 are console steps (README.md).
# The us-west-2 stack is in west.tf.

data "aws_availability_zones" "available" {
  state = "available"
}

# AMI from the SSM public parameter (no hard-coded AMI IDs).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# CloudFront's origin-facing IP ranges, maintained by AWS. Used by the bad
# origin's SG and by the ALB SG when lock_alb_sg = true. As an SG rule source it
# counts as its max-entries weight against the rules-per-SG quota (60), so each
# SG references it once.
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

locals {
  azs         = slice(data.aws_availability_zones.available.names, 0, 2) # an ALB needs two AZs
  vpc_cidr    = "10.40.0.0/16"
  public_cidr = { for i, az in local.azs : az => cidrsubnet(local.vpc_cidr, 8, i + 1) } # 10.40.1.0/24, 10.40.2.0/24

  # web-1 in the first AZ, web-2 in the second.
  web = {
    "web-1" = local.azs[0]
    "web-2" = local.azs[1]
  }
}

# --- Network ----------------------------------------------------------------

#trivy:ignore:AWS-0178 Flow Logs need a service role the lab role can't create (ADR 0007); not part of this lab.
resource "aws_vpc" "main" {
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true # Route 53 private hosted zone (step 8)
  enable_dns_hostnames = true # public DNS name for the bad origin; private hosted zone

  tags = { Name = "lab4-vpc" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "lab4-igw" }
}

resource "aws_subnet" "public" {
  for_each = local.public_cidr

  vpc_id            = aws_vpc.main.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = { Name = "lab4-public-${substr(each.key, -1, 1)}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "lab4-public" }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# --- ALB security group (the ALB itself is a console step) -----------------

resource "aws_security_group" "alb" {
  name        = "lab4-alb"
  description = "us-east-1 ALB: HTTP in (open or CloudFront only), HTTP to the web instances"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "lab4-alb" }
}

# Why: steps 1-3b and 7 curl the ALB directly (and Global Accelerator keeps the
# client IP), so port 80 is open while lock_alb_sg = false.
resource "aws_vpc_security_group_ingress_rule" "alb_http_open" {
  count = var.lock_alb_sg ? 0 : 1

  security_group_id = aws_security_group.alb.id
  description       = "HTTP from anywhere (lock_alb_sg = false)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  #trivy:ignore:AWS-0107 Public lab ALB; step 3c replaces this with the CloudFront prefix list.
  cidr_ipv4 = "0.0.0.0/0"
}

# Why: step 3c, origin protection at the network layer: only CloudFront's
# origin-facing IPs can reach the ALB at all.
resource "aws_vpc_security_group_ingress_rule" "alb_http_cloudfront" {
  count = var.lock_alb_sg ? 1 : 0

  security_group_id = aws_security_group.alb.id
  description       = "HTTP from CloudFront origin-facing IPs only (lock_alb_sg = true)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
}

# Why: the ALB forwards requests and runs health checks on port 80 of the web
# instances, and nothing else.
resource "aws_vpc_security_group_egress_rule" "alb_to_web" {
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP to the web instances (requests and health checks)"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.web.id
}

# --- Web instances ------------------------------------------------------------

resource "aws_security_group" "web" {
  name        = "lab4-web"
  description = "Web instances: HTTP from the ALB only, HTTPS out for SSM and dnf"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "lab4-web" }
}

# Why: only the ALB talks to the web server (no direct access around it).
resource "aws_vpc_security_group_ingress_rule" "web_http_from_alb" {
  security_group_id            = aws_security_group.web.id
  description                  = "HTTP from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id
}

# Why: SSM Session Manager and dnf (AL2023 repos are HTTPS).
resource "aws_vpc_security_group_egress_rule" "web_https" {
  security_group_id = aws_security_group.web.id
  description       = "HTTPS for SSM and dnf"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  #trivy:ignore:AWS-0104 SSM and repo endpoints have no fixed IPs; VPC endpoints would cost more than the lab.
  cidr_ipv4 = "0.0.0.0/0"
}

# Why: step 8, curl the ALB by its private hosted zone name from an instance.
resource "aws_vpc_security_group_egress_rule" "web_http_out" {
  security_group_id = aws_security_group.web.id
  description       = "HTTP out (curl app.lab.internal in step 8)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  #trivy:ignore:AWS-0104 The ALB's public IPs change; lab test traffic only.
  cidr_ipv4 = "0.0.0.0/0"
}

resource "aws_instance" "web" {
  for_each = local.web

  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public[each.value].id
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = aws_iam_instance_profile.instance.name

  # Public IP for SSM and dnf without a NAT gateway (cheaper: $0.005/h). The SG
  # still only lets the ALB in.
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/web/user-data.sh.tftpl", {
    name          = "lab4-${each.key}"
    region        = var.region
    server_py_b64 = base64encode(file("${path.module}/web/server.py"))
  })

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab4-${each.key}" }

  depends_on = [aws_route_table_association.public]

  lifecycle {
    # A new AMI or an edited server.py shouldn't replace instances mid-lab
    # (target group registrations would go with them).
    ignore_changes = [ami, user_data]
  }
}

# --- Bad origin (step 5: CloudFront 502) --------------------------------------

resource "aws_security_group" "bad_origin" {
  name        = "lab4-bad-origin"
  description = "nginx with a self-signed cert: HTTPS from CloudFront only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "lab4-bad-origin" }
}

# Why: CloudFront is the only client; the 502 comes from its TLS handshake.
resource "aws_vpc_security_group_ingress_rule" "bad_origin_https_cloudfront" {
  security_group_id = aws_security_group.bad_origin.id
  description       = "HTTPS from CloudFront origin-facing IPs"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
}

# Why: SSM Session Manager and dnf (installs nginx at boot).
resource "aws_vpc_security_group_egress_rule" "bad_origin_https" {
  security_group_id = aws_security_group.bad_origin.id
  description       = "HTTPS for SSM and dnf"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  #trivy:ignore:AWS-0104 SSM and repo endpoints have no fixed IPs; VPC endpoints would cost more than the lab.
  cidr_ipv4 = "0.0.0.0/0"
}

resource "aws_instance" "bad_origin" {
  ami                         = data.aws_ssm_parameter.al2023.insecure_value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public[local.azs[0]].id
  vpc_security_group_ids      = [aws_security_group.bad_origin.id]
  iam_instance_profile        = aws_iam_instance_profile.instance.name
  associate_public_ip_address = true # CloudFront needs a public origin name

  user_data = file("${path.module}/bad-origin/user-data.sh")

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab4-bad-origin" }

  depends_on = [aws_route_table_association.public]

  lifecycle {
    ignore_changes = [ami, user_data]
  }
}

# --- Instance IAM (path /ans-lab/, managed policy only: ADR 0007) -----------
# IAM is global: the us-west-2 instance uses the same profile.

resource "aws_iam_role" "instance" {
  name = "lab4-instance"
  path = "/ans-lab/"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "instance_ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "instance" {
  name = "lab4-instance"
  path = "/ans-lab/"
  role = aws_iam_role.instance.name
}

# --- Private bucket (step 6: OAC + signed URLs) ---------------------------------
# No bucket policy here: you paste the OAC policy CloudFront generates. Terraform
# doesn't manage aws_s3_bucket_policy, so it leaves that policy alone.

#trivy:ignore:AWS-0089 Access logging would need a second bucket; two test objects.
#trivy:ignore:AWS-0090 Versioning keeps deleted objects (and their cost) around; same-day lab.
resource "aws_s3_bucket" "private" {
  bucket_prefix = "ans-lab4-" # AWS appends a unique suffix
  force_destroy = true        # destroy works with the objects (and OAC policy) in place

  tags = { Name = "lab4-private" }
}

resource "aws_s3_bucket_public_access_block" "private" {
  bucket = aws_s3_bucket.private.id

  block_public_acls       = true
  block_public_policy     = true # the OAC policy grants a service principal, so it isn't "public"
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#trivy:ignore:AWS-0132 SSE-S3 works with OAC as is; SSE-KMS would need a key policy for CloudFront.
resource "aws_s3_bucket_server_side_encryption_configuration" "private" {
  bucket = aws_s3_bucket.private.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "doc" {
  for_each = toset(["doc1", "doc2"])

  bucket       = aws_s3_bucket.private.id
  key          = "private/${each.key}.txt"
  content      = "ans-lab4 ${each.key}: you got this through CloudFront with a valid signature\n"
  content_type = "text/plain"
}
