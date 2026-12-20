# Home Assistant OS, from the vendor's own disk image (decision 015).
resource "proxmox_virtual_environment_vm" "homeassistant" {
  name        = "homeassistant"
  description = "Home Assistant OS. Managed by OpenTofu: terraform/proxmox/homeassistant.tf"
  node_name   = local.node
  vm_id       = 102

  machine = "q35"
  bios    = "ovmf" # the image boots through UEFI only

  cpu {
    type  = "host"
    cores = 2
  }

  memory {
    dedicated = 4096
  }

  efi_disk {
    datastore_id      = var.vm_datastore
    type              = "4m"
    pre_enrolled_keys = false # Secure Boot keys; the image isn't signed with them
  }

  scsi_hardware = "virtio-scsi-single"

  # The image is used only when the VM is created. Home Assistant OS updates
  # itself after that, so a newer image here changes nothing.
  disk {
    datastore_id = var.vm_datastore
    import_from  = "local:import/haos_ova-18.4.qcow2"
    interface    = "scsi0"
    size         = 32
    iothread     = true
    discard      = "on"
    ssd          = true
  }

  # net0: lan, the primary. A DHCP reservation, so the MAC must match hosts.yaml.
  network_device {
    bridge      = "vmbr1" # the provider defaults to vmbr0, the management network
    vlan_id     = local.vlans.lan
    mac_address = upper(local.hosts.homeassistant.macs.net0)
  }

  # net1: iot. Static with no gateway, set inside Home Assistant.
  network_device {
    bridge      = "vmbr1"
    vlan_id     = local.vlans.iot
    mac_address = upper(local.hosts.homeassistant.macs.net1)
  }

  operating_system {
    type = "l26"
  }

  # Home Assistant OS ships the agent. Don't wait for it to report an address:
  # a plan would hang whenever the VM has no DHCP lease.
  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  on_boot = true
  startup {
    order = 2
  }
}
