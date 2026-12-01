variable "region" {
  description = "Region for the lab. The lab role only works in us-east-1 and us-west-2."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.region)
    error_message = "The ans-lab-terraform role can only act in us-east-1 and us-west-2."
  }
}

variable "ike_peer_cidrs" {
  description = <<-EOT
    Sources allowed to reach the router on UDP 500/4500. AWS tunnel outside IPs
    aren't known until the VPN exists, so this starts open. After step 3, set it
    to the two tunnel outside IPs as /32s and apply again to tighten it.
  EOT
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
