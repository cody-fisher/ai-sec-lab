terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Credentials come from AWS_PROFILE=ans-lab-tf in the owner's shell (ADR 0007).
# Primary Region: everything except the Global Accelerator failover target.
provider "aws" {
  region = var.region

  default_tags {
    tags = local.default_tags
  }
}

# Second Region: only the Global Accelerator failover stack (west.tf).
provider "aws" {
  alias  = "west"
  region = var.west_region

  default_tags {
    tags = local.default_tags
  }
}

locals {
  default_tags = {
    Project  = "ans-labs"
    Lab      = "lab4-edge"
    Owner    = "cody"
    DeleteBy = "same-day"
  }
}
