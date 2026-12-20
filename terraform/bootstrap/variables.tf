variable "state_passphrase" {
  description = "Passphrase for OpenTofu state encryption. Stored in the password manager; supply it as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "The pbkdf2 key provider needs a passphrase of at least 16 characters."
  }
}

variable "sso_user_name" {
  description = "IAM Identity Center user name that gets the homelab-tofu permission set."
  type        = string
  default     = "your-user-name"
}
