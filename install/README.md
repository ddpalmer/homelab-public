# Unattended installs

Files that install each box without questions ([decision 010](../docs/decisions/010-rebuild-from-zero.md), #54). Ansible takes over after the first boot. Commands are for WSL.

| Box | Files | Status |
| --- | --- | --- |
| `pve` (Proxmox VE) | [`proxmox/`](proxmox/) | Written, not used on the real host yet |
| `nas1` (Debian) | — | To do |
| Pis (Raspberry Pi OS) | — | To do |

No secrets are in these files. The Proxmox build script adds the root password's hash, so **a finished ISO or USB stick is secret**. `*.iso` is gitignored.

## Ansible's SSH key

One key, only for Ansible, with a passphrase. `ssh-agent` holds it while you work, so you type the passphrase once. Its public half goes into every install.

Create it once, and save the passphrase in the password manager:

```sh
ssh-keygen -t ed25519 -f ~/.ssh/homelab_ansible -C homelab-ansible
```

Ubuntu already runs an agent under systemd, but a WSL shell isn't told where it is. Add this to `~/.bashrc`, then open a new terminal:

```sh
export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/openssh_agent"
```

Before running Ansible, load the key for 4 hours:

```sh
ssh-add -t 4h ~/.ssh/homelab_ansible
```

## Proxmox on `pve`

[`answer.toml`](proxmox/answer.toml) sets the address, the network port names and the disk. **It erases the WD SN520 and nothing else.** The host playbook sets up the two 990 PROs afterwards ([drive layout](../docs/network-plan.md#ms-01-drives-pve)).

### Build the USB stick

1. Install the tools. Proxmox's assistant isn't in Ubuntu's repos, so get the newest `proxmox-auto-install-assistant_*_amd64.deb` from [Proxmox's repo](http://download.proxmox.com/debian/pve/dists/trixie/pve-no-subscription/binary-amd64/):

    ```sh
    sudo apt install xorriso ./proxmox-auto-install-assistant_*_amd64.deb
    ```

2. Download the Proxmox VE ISO and check it against the SHA256 on [the download page](https://www.proxmox.com/en/downloads/proxmox-virtual-environment/iso). Use 9.3-1 or newer.
3. Build the unattended ISO. It asks for a root password, for the console and the web UI (SSH is key-only). Save it in the password manager.

    ```sh
    bash install/proxmox/build-iso.sh ~/proxmox-ve_9.3-1.iso ~/pve.iso
    ```

4. Write `pve.iso` to a USB stick from Windows: Rufus in **DD mode**, or balenaEtcher.

### Install

1. In the one-time boot menu (F7), pick the USB stick. The automated install starts by itself after a short countdown.
2. Remove the stick when it reboots, or it could install again.
3. From a laptop on `mgmt`: `ssh -i ~/.ssh/homelab_ansible root@10.20.10.10`.
4. Run the [host playbook](../ansible/playbooks/README.md#first-run-phase-2).

If the installer stops, it's probably the disk or network filter. On the installer's console, `udevadm info /dev/nvme0n1 | grep ID_MODEL` shows what the disk filter has to match.

**Reinstalling later** keeps the VM disks: only the SN520 is erased, and the playbook imports the existing pool. The VMs' definitions are on the SN520 though (`/etc/pve`), so restore those from a backup; don't let OpenTofu create new VMs over the old disks.
