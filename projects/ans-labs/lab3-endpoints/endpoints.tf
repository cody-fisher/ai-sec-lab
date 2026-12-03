# Interface endpoints so Session Manager works without internet access: always
# in VPC B, and in VPC A too while var.vpc_a_ssm_endpoints is true (so you can
# reach instance A before the NAT gateway exists).
#
# Cost: $0.01 per endpoint per AZ-hour, plus $0.01/GB processed.
#   VPC B: 3 endpoints x 1 AZ = $0.03/h
#   VPC A: 3 endpoints x 1 AZ = $0.03/h (if enabled)
#
# The S3 endpoints (gateway and interface) are the exam subject: console only.

locals {
  ssm_services = ["ssm", "ssmmessages", "ec2messages"]

  endpoint_vpcs = {
    a = { vpc_id = aws_vpc.a.id, subnet_id = aws_subnet.a_private.id, cidr = aws_vpc.a.cidr_block }
    b = { vpc_id = aws_vpc.b.id, subnet_id = aws_subnet.b_private.id, cidr = aws_vpc.b.cidr_block }
  }

  # VPCs that get the Session Manager endpoints.
  ssm_vpcs = var.vpc_a_ssm_endpoints ? ["a", "b"] : ["b"]

  # "b-ssm" => { vpc = "b", service = "ssm" }, ...
  ssm_endpoints = {
    for pair in setproduct(local.ssm_vpcs, local.ssm_services) :
    "${pair[0]}-${pair[1]}" => { vpc = pair[0], service = pair[1] }
  }
}

resource "aws_security_group" "ssm_endpoints" {
  for_each = toset(local.ssm_vpcs)

  name        = "lab3-${each.key}-ssm-endpoints"
  description = "Session Manager endpoints: HTTPS from inside VPC ${upper(each.key)}"
  vpc_id      = local.endpoint_vpcs[each.key].vpc_id

  # No egress rules: endpoints only answer, and SGs are stateful.
  tags = { Name = "lab3-${each.key}-ssm-endpoints" }
}

# Why: the SSM agent on the instance calls the endpoints on 443.
resource "aws_vpc_security_group_ingress_rule" "ssm_endpoints_https" {
  for_each = toset(local.ssm_vpcs)

  security_group_id = aws_security_group.ssm_endpoints[each.key].id
  description       = "HTTPS from VPC ${upper(each.key)} (SSM agent)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = local.endpoint_vpcs[each.key].cidr
}

resource "aws_vpc_endpoint" "ssm" {
  for_each = local.ssm_endpoints

  vpc_id              = local.endpoint_vpcs[each.value.vpc].vpc_id
  service_name        = "com.amazonaws.${var.region}.${each.value.service}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [local.endpoint_vpcs[each.value.vpc].subnet_id] # one AZ only
  security_group_ids  = [aws_security_group.ssm_endpoints[each.value.vpc].id]
  private_dns_enabled = true # the agent uses the normal ssm.<region>.amazonaws.com names

  tags = { Name = "lab3-${each.value.vpc}-vpce-${each.value.service}" }
}
