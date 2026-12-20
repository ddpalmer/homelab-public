# Day-to-day access for every config except this one (#33): the homelab-tofu
# permission set can read and write state under the prefixes below, nothing else.
# aws-admin stays for this config, which manages the bucket and this access.

locals {
  # One state prefix per config: add the directory name here when adding a config
  # to terraform/. Never "bootstrap": its state stays admin-only.
  state_prefixes = ["proxmox"]
}

data "aws_caller_identity" "current" {}

# Identity Center itself was enabled by hand in the console (2026-12-07).
data "aws_ssoadmin_instances" "this" {}

locals {
  sso_instance_arn  = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)
}

data "aws_identitystore_user" "owner" {
  identity_store_id = local.identity_store_id

  alternate_identifier {
    unique_attribute {
      attribute_path  = "UserName"
      attribute_value = var.sso_user_name
    }
  }
}

resource "aws_ssoadmin_permission_set" "tofu" {
  name             = "homelab-tofu"
  description      = "Day-to-day OpenTofu: read and write state, nothing else"
  instance_arn     = local.sso_instance_arn
  session_duration = "PT8H" # a working day; little harm is possible with it
}

data "aws_iam_policy_document" "tofu" {
  # On the whole bucket: without it, a state file that doesn't exist yet returns
  # 403 instead of 404, and a new config's first init fails. Exposes key names only.
  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "ReadWriteState"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = [for p in local.state_prefixes : "${aws_s3_bucket.state.arn}/${p}/*"]
  }

  # Deleting is for releasing the lock only, so state files can't be deleted.
  statement {
    sid       = "ReleaseLock"
    actions   = ["s3:DeleteObject"]
    resources = [for p in local.state_prefixes : "${aws_s3_bucket.state.arn}/${p}/*.tflock"]
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "tofu" {
  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.tofu.arn
  inline_policy      = data.aws_iam_policy_document.tofu.json
}

resource "aws_ssoadmin_account_assignment" "tofu" {
  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.tofu.arn

  principal_type = "USER"
  principal_id   = data.aws_identitystore_user.owner.user_id

  target_type = "AWS_ACCOUNT"
  target_id   = data.aws_caller_identity.current.account_id
}
