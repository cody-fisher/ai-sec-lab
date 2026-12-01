# VPC "onprem": the simulated data centre with a strongSwan + FRR router.

#trivy:ignore:AWS-0178 Flow Logs need a service role the lab role can't create (ADR 0007); console step if wanted.
resource "aws_vpc" "onprem" {
  cidr_block           = local.onprem_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "lab2-onprem" }
}

resource "aws_internet_gateway" "onprem" {
  vpc_id = aws_vpc.onprem.id

  tags = { Name = "lab2-onprem" }
}

resource "aws_subnet" "onprem_public" {
  vpc_id            = aws_vpc.onprem.id
  cidr_block        = "172.16.1.0/24"
  availability_zone = local.az

  tags = { Name = "lab2-onprem-public" }
}

resource "aws_route_table" "onprem_public" {
  vpc_id = aws_vpc.onprem.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.onprem.id
  }

  tags = { Name = "lab2-onprem-public" }
}

resource "aws_route_table_association" "onprem_public" {
  subnet_id      = aws_subnet.onprem_public.id
  route_table_id = aws_route_table.onprem_public.id
}

# --- Router security group ---------------------------------------------------
# Security groups only see the outer packets. Traffic to and from cloud runs
# inside ESP-in-UDP 4500 (NAT-T, because the EIP is 1:1 NAT), so the IKE/NAT-T
# rules are the ones that matter.

resource "aws_security_group" "router" {
  name        = "lab2-onprem-router"
  description = "IPsec from AWS tunnel endpoints, egress for apt and SSM"
  vpc_id      = aws_vpc.onprem.id

  tags = { Name = "lab2-onprem-router" }
}

# Why: IKE (500) and NAT-T (4500) from the AWS tunnel endpoints. Their IPs aren't
# known until the VPN exists, so this starts at 0.0.0.0/0; narrow it with
# var.ike_peer_cidrs after step 3.
resource "aws_vpc_security_group_ingress_rule" "router_ike" {
  for_each = {
    for pair in setproduct(var.ike_peer_cidrs, [500, 4500]) :
    "${pair[0]}-${pair[1]}" => { cidr = pair[0], port = pair[1] }
  }

  security_group_id = aws_security_group.router.id
  description       = "IKE/NAT-T from AWS VPN tunnel endpoints"
  ip_protocol       = "udp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.cidr
}

# Why: allows pings from cloud. They normally arrive tunnelled (see the note
# above), so this rule only matters if cloud traffic ever reaches the ENI
# un-encapsulated.
resource "aws_vpc_security_group_ingress_rule" "router_icmp_from_cloud" {
  security_group_id = aws_security_group.router.id
  description       = "ICMP from cloud VPC"
  ip_protocol       = "icmp"
  from_port         = -1
  to_port           = -1
  cidr_ipv4         = local.cloud_cidr
}

# Why: SSM Session Manager and HTTPS package mirrors.
resource "aws_vpc_security_group_egress_rule" "router_https" {
  security_group_id = aws_security_group.router.id
  description       = "HTTPS for SSM and package mirrors"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  #trivy:ignore:AWS-0104 SSM and mirror endpoints have no fixed IPs; VPC endpoints would cost more than the lab.
  cidr_ipv4 = "0.0.0.0/0"
}

# Why: the Ubuntu EC2 archive mirrors serve apt over plain HTTP (packages are signed).
resource "aws_vpc_security_group_egress_rule" "router_http" {
  security_group_id = aws_security_group.router.id
  description       = "HTTP for Ubuntu apt mirrors"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  #trivy:ignore:AWS-0104 Ubuntu mirrors have no fixed IPs; apt packages are signed.
  cidr_ipv4 = "0.0.0.0/0"
}

# Why: the router starts IKE (auto=start) to the AWS tunnel endpoints. Same
# sources as the ingress rule, so narrowing var.ike_peer_cidrs tightens both.
resource "aws_vpc_security_group_egress_rule" "router_ike" {
  for_each = {
    for pair in setproduct(var.ike_peer_cidrs, [500, 4500]) :
    "${pair[0]}-${pair[1]}" => { cidr = pair[0], port = pair[1] }
  }

  security_group_id = aws_security_group.router.id
  description       = "IKE/NAT-T to AWS VPN tunnel endpoints"
  ip_protocol       = "udp"
  from_port         = each.value.port
  to_port           = each.value.port
  #trivy:ignore:AWS-0104 Starts at 0.0.0.0/0 until the tunnel IPs exist; narrow with var.ike_peer_cidrs.
  cidr_ipv4 = each.value.cidr
}

# --- Router IAM (path /ans-lab/, managed policy only: ADR 0007) ---------------

resource "aws_iam_role" "router" {
  name = "lab2-onprem-router"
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

resource "aws_iam_role_policy_attachment" "router_ssm" {
  role       = aws_iam_role.router.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "router" {
  name = "lab2-onprem-router"
  path = "/ans-lab/"
  role = aws_iam_role.router.name
}

# --- Router instance ---------------------------------------------------------

resource "aws_instance" "router" {
  ami                    = data.aws_ssm_parameter.ubuntu_2404.insecure_value
  instance_type          = "t3.small"
  subnet_id              = aws_subnet.onprem_public.id
  vpc_security_group_ids = [aws_security_group.router.id]
  iam_instance_profile   = aws_iam_instance_profile.router.name

  # It forwards traffic for 172.16.0.0/16, so it isn't the source/destination.
  source_dest_check = false

  # A temporary public IP so apt works at first boot. The EIP below replaces it
  # a few seconds later (user_data retries apt if that happens mid-install).
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/router/user-data.yaml.tftpl", {
    render_router_b64 = base64encode(file("${path.module}/router/render-router.sh"))
  })

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "lab2-onprem-router" }

  depends_on = [aws_route_table_association.onprem_public]

  lifecycle {
    # Don't replace the router (or stop/start it) mid-lab because a new AMI came
    # out or render-router.sh changed. To pick up a new script, paste it in
    # over SSM or run `terraform apply -replace=aws_instance.router`.
    ignore_changes = [ami, user_data]
  }
}

# Customer gateway IP: must stay stable, so it's an EIP.
resource "aws_eip" "router" {
  domain   = "vpc"
  instance = aws_instance.router.id

  tags = { Name = "lab2-onprem-router" }

  depends_on = [aws_internet_gateway.onprem]
}
