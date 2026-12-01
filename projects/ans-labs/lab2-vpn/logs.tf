# Log group for the Site-to-Site VPN tunnel activity logs (IKE/IPsec
# negotiation, DPD, tunnel up/down). You pick it in the VPN wizard under each
# tunnel's options; the VPN itself stays a console step. Terraform owns the
# group so `terraform destroy` removes it with the rest of the lab.
resource "aws_cloudwatch_log_group" "vpn_tunnels" {
  name              = "/ans-labs/lab2-vpn/vpn-tunnels"
  retention_in_days = 1 # a same-day lab; old logs have no value
}
