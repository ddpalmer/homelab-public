# The router (decision 005, #11). Its only network ports are the passed-through
# X710-DA2: ixl0 = WAN, ixl1 = LAN trunk. No virtual NICs, so no Proxmox bridge
# carries its traffic.
resource "proxmox_virtual_environment_vm" "opnsense" {
  name        = "opnsense"
  description = "Router and firewall. Managed by OpenTofu: terraform/proxmox/opnsense.tf"
  node_name   = local.node
  vm_id       = 100

  # Never restart the router as a side effect of an apply. A change that needs a
  # restart fails or warns instead, and waits for a planned window.
  reboot_after_update = false

  machine = "q35" # needed for PCIe passthrough
  bios    = "seabios"

  cpu {
    type  = "host"
    cores = 4
  }

  # Passthrough pins all of it, so ballooning can't work: leave floating unset.
  memory {
    dedicated = 8192
  }

  scsi_hardware = "virtio-scsi-single"

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = 64
    iothread     = true
    discard      = "on"
    ssd          = true
  }

  cdrom {
    file_id   = var.opnsense_installer_attached ? "local:iso/OPNsense-26.7-dvd-amd64.iso" : "none"
    interface = "ide2"
  }

  # The empty disk falls through to the installer; once installed, the disk wins.
  boot_order = ["scsi0", "ide2"]

  # Both functions of the card. By mapping, not address: only root@pam may attach
  # a raw PCI device.
  hostpci {
    device  = "hostpci0"
    mapping = "x710-da2"
    pcie    = true
  }

  operating_system {
    type = "other" # FreeBSD
  }

  # Off until the os-qemu-guest-agent plugin is installed. Without the agent,
  # shutdown goes through ACPI, which OPNsense handles.
  agent {
    enabled = false
  }

  # First up, and everything else waits a minute for the network.
  on_boot = true
  startup {
    order    = 1
    up_delay = 60
  }

  lifecycle {
    # Pinned to P-cores by Ansible: Proxmox lets only root@pam set affinity.
    ignore_changes = [cpu[0].affinity]
  }
}
