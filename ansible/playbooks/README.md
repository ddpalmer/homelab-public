# Playbooks

Run from `ansible/` in WSL, so `ansible.cfg` is picked up.

## `proxmox.yml`: the Proxmox host

Sets up `pve` after its unattended install (#33), in [rebuild Phase 2](../../docs/rebuild-plan.md#phase-2-proxmox-host-no-household-downtime). Settings are in [`host_vars/pve/`](../inventory/host_vars/pve/main.yml); addresses and MACs come from [`network/`](../../network/). **Not run on the real host yet.** Linted, and the mapping, permission and storage steps tested against stand-in commands (2026-12-19).

| Tag | What it does |
| --- | --- |
| (always) | Stops unless `nic0` and `nic2` have the MACs in `hosts.yaml` |
| `network` | Interfaces, the temporary internet link, DNS; the web UI and SSH on `mgmt` only, SSH with keys only |
| `packages` | No-subscription repo, tools. Upgrades only with `-e proxmox_upgrade=true` |
| `kernel` | IOMMU options, a 1080p console, VFIO modules |
| `storage` | The ZFS mirror `vmpool` for VM disks: imports it if it exists, creates it if not. Limits ZFS's cache to 8 GiB |
| `mapping` | PCI mapping `x710-da2`, with the IDs read from the card |
| `images` | OPNsense and Home Assistant images, checksums verified |
| `access` | OpenTofu's user, roles and permissions |
| `pinning` | Pins OPNsense to the P-cores, once VM 100 exists |

### First run (Phase 2)

Before it: Proxmox is [installed](../../install/README.md#proxmox-on-pve), Ansible's SSH key is loaded (`ssh-add -t 4h ~/.ssh/homelab_ansible`), the laptop is on `mgmt`, and Sodola port 7 is a trunk with VLAN 99 tagged.

```sh
ansible-playbook playbooks/proxmox.yml -e proxmox_upgrade=true -e proxmox_wipe_vm_disks=true
ssh -i ~/.ssh/homelab_ansible root@10.20.10.10 reboot
ansible-playbook playbooks/proxmox.yml --check --diff   # should change nothing
```

**`proxmox_wipe_vm_disks=true` erases both 990 PROs.** It's only for the first run, because they hold old data. Without it, the playbook stops rather than touch a drive that isn't empty. If `vmpool` already exists, it's used or imported, never erased. If the erase fails because a drive is busy, an old LVM volume group is active on it: find it with `pvs` and turn it off with `vgchange -an <name>`.

Skip `--check` on the very first run: later steps need the packages and network that earlier ones set up. If the network step goes wrong, use AMT KVM: the old file is next to `/etc/network/interfaces`, with a timestamp.

**The API token** is made by hand, because Proxmox shows its value only once. Save it in the password manager:

```sh
ssh -i ~/.ssh/homelab_ansible root@10.20.10.10 pveum user token add tofu@pve homelab --privsep 0
```

### Later

- **After OpenTofu creates the OPNsense VM:** `--tags pinning`, then shut down and start the VM.
- **Once OPNsense routes `mgmt` (Phase 3):** set `proxmox_uplink: opnsense` in `host_vars/pve/main.yml` and run `--tags network`.
- **New image version:** change it in `host_vars/pve/main.yml` and in `terraform/proxmox/`. The old file stays until you delete it.

### What OpenTofu's token can do

It can manage VMs, use the two storages and attach the X710 mapping. It can put a VM only on `vmbr1`, and only on the VLANs in `proxmox_tofu_vlans` (`lan`, `iot`, `lab`), so a mistake can't reach `mgmt` or `storage`. Add a VLAN there before using it in `terraform/proxmox/`. `Sys.Modify` applies to `/` only and isn't passed down; Proxmox requires it to set a VM's startup order.
