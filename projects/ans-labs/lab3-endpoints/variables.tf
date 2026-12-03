variable "region" {
  description = "Region for the lab. The lab role only works in us-east-1 and us-west-2. The IPAM child pool's locale must match."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.region)
    error_message = "The ans-lab-terraform role can only act in us-east-1 and us-west-2."
  }
}

variable "ipam_pool_id" {
  description = "ID of the IPAM child pool (10.0.0.0/12, locale us-east-1) you created in the console. Both VPCs take a /20 from it."
  type        = string

  validation {
    condition     = can(regex("^ipam-pool-[0-9a-f]+$", var.ipam_pool_id))
    error_message = "Expected an IPAM pool ID like ipam-pool-0123456789abcdef0 (the child pool, not the top pool)."
  }
}

variable "vpc_a_ssm_endpoints" {
  description = <<-EOT
    Session Manager endpoints (ssm, ssmmessages, ec2messages) in VPC A too.
    Without them you can't open a session to instance A until the NAT gateway
    exists, so the "before NAT" test can't run, and SSM traffic would keep the
    NAT's byte count rising in the gateway endpoint test. About $0.03/h.
  EOT
  type        = bool
  default     = true
}
