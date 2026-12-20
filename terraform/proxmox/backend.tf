terraform {
  backend "s3" {
    bucket       = "example-homelab-tofu-state"
    key          = "proxmox/terraform.tfstate" # the prefix homelab-tofu may write (terraform/bootstrap/sso.tf)
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
