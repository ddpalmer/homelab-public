# VMs on pve (decision 006). Ansible owns the host side: the images, the PCI
# mapping and CPU pinning that these VMs rely on. See README.md.

locals {
  # The same files Ansible reads, so an address, MAC or VLAN is written once.
  hosts = { for h in yamldecode(file("${path.module}/../../network/hosts.yaml")).hosts : h.name => h }
  vlans = { for v in yamldecode(file("${path.module}/../../network/vlans.yaml")).vlans : v.name => v.id }

  node = "pve"
}

# The API token comes from PROXMOX_VE_API_TOKEN. The certificate is checked: the
# control node trusts pve's own CA (README.md), so there's no insecure = true.
provider "proxmox" {
  endpoint = "https://${local.hosts[local.node].addresses.mgmt}:8006/"
}
