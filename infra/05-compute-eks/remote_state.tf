data "terraform_remote_state" "upstream" {
  for_each = toset(["01-network", "02-databases", "03-messaging", "04-security-edge"])

  backend = "s3"

  config = {
    bucket = var.state_bucket
    key    = "${each.key}/terraform.tfstate"
    region = var.aws_region
  }
}

locals {
  network   = data.terraform_remote_state.upstream["01-network"].outputs
  databases = data.terraform_remote_state.upstream["02-databases"].outputs
  messaging = data.terraform_remote_state.upstream["03-messaging"].outputs
  edge      = data.terraform_remote_state.upstream["04-security-edge"].outputs
}
