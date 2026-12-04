variable "region" {
  description = "Primary Region. us-east-1: the CloudFront-scope WAF web ACL and CloudFront certificates live there."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = var.region == "us-east-1"
    error_message = "Lab 4 needs us-east-1 as the primary Region (CloudFront WAF and ACM for CloudFront)."
  }
}

variable "west_region" {
  description = "Second Region for the Global Accelerator failover stack. The lab role only works in us-east-1 and us-west-2."
  type        = string
  default     = "us-west-2"

  validation {
    condition     = var.west_region == "us-west-2"
    error_message = "The ans-lab-terraform role can only act in us-east-1 and us-west-2, and us-east-1 is the primary."
  }
}

variable "lock_alb_sg" {
  description = <<-EOT
    false: the us-east-1 ALB security group allows port 80 from anywhere.
    true: port 80 only from the CloudFront origin-facing managed prefix list
    (roadmap step 3c). Set it back to false before step 7: Global Accelerator
    traffic doesn't come from that prefix list.
  EOT
  type        = bool
  default     = false
}
