# Proxmox VMs

Creates the VMs on `pve` with the [`bpg/proxmox`](https://github.com/bpg/terraform-provider-proxmox) provider ([decision 006](../../docs/decisions/006-config-as-code-tooling.md), #33). First applied in [rebuild Phase 3](../../docs/rebuild-plan.md#phase-3-opnsense-behind-the-eero-no-downtime); until then CI only validates it.

| VMID | VM | CPU / RAM / disk | Network |
| --- | --- | --- | --- |
| 100 | `opnsense` ([opnsense.tf](opnsense.tf)) | 4 / 8 GiB / 64 GB | The X710-DA2, passed through. No virtual NICs |
| 101 | `win11` ([win11.tf](win11.tf)), off until #27 | 4 / 8 GiB / 100 GB | `vmbr1`, VLAN 50 (`lan`) |
| 102 | `homeassistant` ([homeassistant.tf](homeassistant.tf)) | 2 / 4 GiB / 32 GB | `vmbr1`, VLAN 50 (`lan`) and VLAN 60 (`iot`) |

**Where the sizes come from** (checked 2026-12-19). Raising CPU or RAM later takes an edit and a restart. Disks can grow but not shrink, and on thin storage they only use what's written.

| VM | Published guidance | Why this size |
| --- | --- | --- |
| `opnsense` | [OPNsense](https://docs.opnsense.org/manual/hardware.html) recommends 8 GB RAM and a 120 GB SSD; 40 GB is its "reasonable" tier | 8 GiB as recommended. 64 GB leaves room for logs. 4 cores is a starting point for 7 Gbps: measure it at the cutover. Suricata would need more |
| `homeassistant` | [Home Assistant](https://www.home-assistant.io/installation/alternative/) asks for 2 vCPU and 2 GB | Twice the RAM, for add-ons. 32 GB is the image's usual size |
| `win11` | [Microsoft's](https://learn.microsoft.com/en-us/windows/whats-new/windows-11-requirements) minimum is 2 vCPU, 4 GB and 64 GB. The finance app itself needs little | Twice the CPU and RAM minimums, so the desktop feels normal, and disk space for Windows updates |

MACs and VLAN IDs come from [`network/`](../../network/), so change them there.

## What Ansible has to do first

This config uses a limited API token, and some steps need root on the host. The [host playbook](../../ansible/playbooks/README.md) does these before the first apply, except the token, which you create by hand:

| On `pve` | Why OpenTofu doesn't do it |
| --- | --- |
| PCI resource mapping `x710-da2` for `0000:01:00`, both functions. Never map by ID: the onboard X710 has the same one | Only `root@pam` can attach a PCI device without a mapping. The mapping also records the IOMMU group, which the host knows |
| `OPNsense-26.7-dvd-amd64.iso` in `local:iso`, unpacked from the `.bz2`, checksum verified | Downloading to the host needs `Sys.Modify` |
| `haos_ova-18.4.qcow2` in `local:import`, unpacked from the `.xz`, checksum verified. The `import` content type enabled on `local` | Home Assistant ships it only as `.xz`, and Proxmox can't import a compressed image through the API |
| The role, user and token below | It can't create its own credentials |

**After the first apply,** run the playbook again with `--tags pinning` to pin OPNsense to the P-cores, then restart the VM. Proxmox lets only `root@pam` set affinity, so OpenTofu ignores that setting.

**The token's permissions** are in [`host_vars/pve/`](../../ansible/inventory/host_vars/pve/main.yml), worked out from Proxmox's source and **not tested yet**. They cover VMs, two storages and the X710 mapping. VMs can only go on `vmbr1`, and only on the `lan`, `iot` and `lab` VLANs: add a VLAN to `proxmox_tofu_vlans` before using it here.

## Running it (WSL)

Once, so the API's certificate is trusted instead of ignored:

```sh
scp -i ~/.ssh/homelab_ansible root@10.20.10.10:/etc/pve/pve-root-ca.pem /tmp/pve-ca.crt
sudo mv /tmp/pve-ca.crt /usr/local/share/ca-certificates/ && sudo update-ca-certificates
```

Each time. The passphrase and the token are in the password manager:

```sh
export AWS_PROFILE=homelab-tofu && aws sso login
read -rs TF_VAR_state_passphrase && export TF_VAR_state_passphrase
read -rs PROXMOX_VE_API_TOKEN && export PROXMOX_VE_API_TOKEN   # tofu@pve!homelab=<value>
cd terraform/proxmox
tofu init
tofu plan
```

## Building the Windows VM

Waits on the Windows 11 Pro license (#27). Installed by hand the first time; a Packer template may replace this later.

1. Upload the Windows 11 and `virtio-win` ISOs to `local`. In [variables.tf](variables.tf), set `win11_enabled` to `true` and `win11_installer_iso` to the Windows ISO, then apply.
2. Windows setup won't see the disk at first. In the Proxmox UI, switch the CD drive to the `virtio-win` ISO, load the `vioscsi` driver, then switch back to the Windows ISO.
3. Once Windows is running, put the `virtio-win` ISO in again and run `virtio-win-gt-x64.msi` (network and other drivers) and the QEMU guest agent installer.
4. Set `win11_installer_iso` to `none` and add `protection = true` to the VM, then apply.

**Never set `win11_enabled` back to `false`** once the finance app is in use: that deletes the VM.

## After OPNsense is installed

Set `opnsense_installer_attached` to `false` in [variables.tf](variables.tf) and apply, so the router doesn't depend on an ISO file to start. At the cutover, add `protection = true` to the VM, which makes Proxmox refuse to delete it.

OpenTofu never restarts this VM on its own (`reboot_after_update = false`). A change that needs a restart fails or warns, and waits for a planned window.
