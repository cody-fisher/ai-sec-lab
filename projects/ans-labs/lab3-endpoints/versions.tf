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
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project  = "ans-labs"
      Lab      = "lab3-endpoints"
      Owner    = "cody"
      DeleteBy = "same-day"
    }
  }
}
