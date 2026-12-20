# State bucket bootstrap

Creates the S3 bucket that holds OpenTofu state for every other config in `terraform/` ([decision 006](../../docs/decisions/006-config-as-code-tooling.md#opentofu-state), #33): versioned, public access blocked, TLS only, old versions expire after 90 days. Locking uses S3's native lock file, so there's no DynamoDB table.

It also creates the `homelab-tofu` permission set in IAM Identity Center ([`sso.tf`](sso.tf)), the everyday credential for the other configs.

## Bootstrap order

The bucket can't hold its own state before it exists, so this config starts with local state and then moves its state into the bucket it created:

1. Apply with local state (no `backend.tf` yet).
2. Add `backend.tf` and run `tofu init -migrate-state`. The state now lives at `bootstrap/terraform.tfstate` in the bucket. Once `tofu plan` from the bucket shows no changes, delete the local `terraform.tfstate` and any `.backup` file (done 2026-12-10).

From then on this config works like the others. If the bucket is ever lost, so is this state: comment out `backend.tf` and start again from step 1. The `homelab-tofu` permission set would still exist in Identity Center, so import it and its assignment, or delete it in the console, before applying.

## Running it (WSL)

Credentials come from the `aws-admin` SSO profile. The state passphrase is in the password manager; `read -s` keeps it out of shell history:

```sh
export AWS_PROFILE=aws-admin
aws sso login
read -rs TF_VAR_state_passphrase && export TF_VAR_state_passphrase
cd terraform/bootstrap
tofu init
tofu plan
```

Every `tofu` command needs the passphrase, `init` included, because the encryption block is read first. Losing the passphrase makes all state unreadable; the fix is re-importing every resource.

## The two AWS profiles

| Profile | Use it for | Can do |
| --- | --- | --- |
| `aws-admin` | This config only | Everything (AdministratorAccess) |
| `homelab-tofu` | Every other config in `terraform/` | List the bucket; read and write state under the prefixes in `sso.tf`; delete lock files there. Nothing else in AWS |

`homelab-tofu` can't read or change this config's state, and it can't delete any state file. A config in a new directory needs its name added to `state_prefixes` in `sso.tf`, applied with `aws-admin`, before its first `tofu init`.

Add the profile once, in `~/.aws/config`, next to `aws-admin`:

```sh
aws configure set sso_session "$(aws configure get sso_session --profile aws-admin)" --profile homelab-tofu
aws configure set sso_account_id "$(aws configure get sso_account_id --profile aws-admin)" --profile homelab-tofu
aws configure set sso_role_name homelab-tofu --profile homelab-tofu
aws configure set region us-east-1 --profile homelab-tofu
```

Both profiles share one SSO session, so a single `aws sso login` covers them.
