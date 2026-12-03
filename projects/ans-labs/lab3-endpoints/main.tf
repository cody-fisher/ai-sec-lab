# Shared lookups, the instance role and the lab bucket. VPC A is in vpc-a.tf,
# VPC B in vpc-b.tf, the Session Manager endpoints in endpoints.tf.

data "aws_availability_zones" "available" {
  state = "available"
}

# AMI from the SSM public parameter (no hard-coded AMI IDs).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  # Everything in one AZ: peering and endpoint traffic stays in-AZ (no
  # cross-AZ data charge), and each interface endpoint is billed for one AZ.
  az = data.aws_availability_zones.available.names[0]

  # /20 from IPAM -> /24 subnets (4 extra bits).
  a_public_cidr  = cidrsubnet(aws_vpc.a.cidr_block, 4, 0)
  a_private_cidr = cidrsubnet(aws_vpc.a.cidr_block, 4, 1)
  b_private_cidr = cidrsubnet(aws_vpc.b.cidr_block, 4, 1)
}

# --- Instance IAM (path /ans-lab/, managed policies only: ADR 0007) ----------
# The brief asks for S3 read on the lab bucket only. The lab role can't create
# an inline or customer managed policy, so this uses AmazonS3ReadOnlyAccess
# (read on every bucket in the account). Acceptable for a same-day lab.

resource "aws_iam_role" "instance" {
  name = "lab3-instance"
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

resource "aws_iam_role_policy_attachment" "instance_s3_read" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess"
}

# One profile for both instances (the brief: "the same profile").
resource "aws_iam_instance_profile" "instance" {
  name = "lab3-instance"
  path = "/ans-lab/"
  role = aws_iam_role.instance.name
}

# --- Lab bucket ---------------------------------------------------------------

#trivy:ignore:AWS-0089 Access logging would need a second bucket; nothing here is worth auditing.
#trivy:ignore:AWS-0090 Versioning keeps deleted objects (and their cost) around; one test object, same-day lab.
resource "aws_s3_bucket" "lab" {
  bucket_prefix = "ans-lab3-" # AWS appends a unique suffix
  force_destroy = true        # destroy works even with the test object in it

  tags = { Name = "lab3-bucket" }
}

resource "aws_s3_bucket_public_access_block" "lab" {
  bucket = aws_s3_bucket.lab.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#trivy:ignore:AWS-0132 SSE-S3 is enough for a test object; a KMS key costs $1/month and adds KMS calls to every test.
resource "aws_s3_bucket_server_side_encryption_configuration" "lab" {
  bucket = aws_s3_bucket.lab.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "test" {
  bucket       = aws_s3_bucket.lab.id
  key          = "test.txt"
  content      = "hello from ans-lab3: if you can read this, the instance reached S3\n"
  content_type = "text/plain"
}

# --- Flow Logs destination ----------------------------------------------------
# The flow log itself is a console step (it needs a service role the lab role
# can't create, ADR 0007). Terraform owns the group so `terraform destroy`
# removes it with the rest of the lab.
#trivy:ignore:AWS-0017 A KMS key costs more than the lab; flow records of a test VPC aren't sensitive.
resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/ans-labs/lab3-endpoints/flow-logs"
  retention_in_days = 1 # a same-day lab; old logs have no value
}
