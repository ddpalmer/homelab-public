# Added after the first apply: the bucket this stack creates also holds its
# own state. To rebuild from nothing, comment this block out, apply with local
# state, then run `tofu init -migrate-state` (see README.md).
terraform {
  backend "s3" {
    bucket       = "example-homelab-tofu-state"
    key          = "bootstrap/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true # SSE on the object; the state is also client-side encrypted (versions.tf)
    use_lockfile = true # S3-native locking, no DynamoDB table
  }
}
