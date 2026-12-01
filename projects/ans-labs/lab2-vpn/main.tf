# Shared lookups. VPC-specific resources live in cloud.tf and onprem.tf.

data "aws_availability_zones" "available" {
  state = "available"
}

# AMIs from SSM public parameters (no hard-coded AMI IDs).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_ssm_parameter" "ubuntu_2404" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  az          = data.aws_availability_zones.available.names[0]
  cloud_cidr  = "10.0.0.0/16"
  onprem_cidr = "172.16.0.0/16"
}
