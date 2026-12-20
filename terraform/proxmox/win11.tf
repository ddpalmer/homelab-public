# Shared Windows 11 desktop for the finance app (#27). Off until it's needed: it waits on
# a Windows 11 Pro license, and nothing else depends on it.
resource "proxmox_virtual_environment_vm" "win11" {
  name        = "win11"
  description = "Windows 11 Pro, shared desktop for the finance app. Managed by OpenTofu: terraform/proxmox/win11.tf"
  node_name   = local.node
  vm_id       = 101

  # Don't restart Windows under someone who has the finance app open.
  reboot_after_update = false

  # Windows 11 requires UEFI, Secure Boot and a TPM 2.0.
  machine = "q35"
  bios    = "ovmf"

  efi_disk {
    datastore_id      = var.vm_datastore
    type              = "4m"
    pre_enrolled_keys = true # Microsoft's Secure Boot keys
  }

  tpm_state {
    datastore_id = var.vm_datastore
    version      = "v2.0"
  }

  cpu {
    type  = "host"
    cores = 4
  }

  memory {
    dedicated = 8192
  }

  scsi_hardware = "virtio-scsi-single"

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = 100
    iothread     = true
    discard      = "on"
    ssd          = true
  }

  # One drive is all the provider supports, so the VirtIO driver ISO is swapped
  # in by hand during setup (README.md).
  cdrom {
    file_id   = var.win11_installer_iso
    interface = "ide2"
  }

  boot_order = ["scsi0", "ide2"]

  # A DHCP reservation, so the MAC must match hosts.yaml.
  network_device {
    bridge      = "vmbr1"
    vlan_id     = local.vlans.lan
    mac_address = upper(local.hosts.win11.macs.net0)
  }

  operating_system {
    type = "win11"
  }

  # Installed by hand from the VirtIO ISO. Don't wait for it to report an address.
  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  on_boot = true
  startup {
    order = 3
  }

  lifecycle {
    # Setting this back to false DESTROYS the VM and the finance app's data.
    enabled = var.win11_enabled
  }
}
