variable "state_passphrase" {
  description = "Passphrase for OpenTofu state encryption. Stored in the password manager; supply it as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "The pbkdf2 key provider needs a passphrase of at least 16 characters."
  }
}

variable "vm_datastore" {
  description = "Proxmox storage for VM disks: the ZFS mirror Ansible creates. Same as proxmox_vm_datastore in host_vars/pve."
  type        = string
  default     = "vmpool"
}

variable "opnsense_installer_attached" {
  description = "Keep the OPNsense installer ISO in the VM's CD drive. Set to false once OPNsense is installed."
  type        = bool
  default     = true
}

variable "win11_enabled" {
  description = "Create the Windows 11 VM (#27). Going back to false destroys it, the finance app's data included."
  type        = bool
  default     = false
}

variable "win11_installer_iso" {
  description = "Windows 11 installer in the VM's CD drive, e.g. local:iso/Win11.iso. Use none once Windows is installed."
  type        = string
  default     = "none"
}
