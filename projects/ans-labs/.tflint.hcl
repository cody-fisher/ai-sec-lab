# tflint config for every lab under projects/ans-labs/ (tfcheck finds it by
# walking up from the lab folder). Run `tflint --init` once to download the
# AWS plugin (from GitHub; tflint verifies its signature).

config {
  # Only the lab's own code. There are no modules.
  call_module_type = "none"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"

  # Offline only: deep_check would call AWS APIs (ADR 0005 for AI tools,
  # and it would need credentials in tflint's environment).
  deep_check = false
}
