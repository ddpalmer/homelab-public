# homelab

[![lint](https://github.com/ddpalmer/homelab-public/actions/workflows/lint.yml/badge.svg)](https://github.com/ddpalmer/homelab-public/actions/workflows/lint.yml)

Design docs, decision records, and runbooks for my home network and homelab: a Proxmox host running an OPNsense router VM, a mergerfs + SnapRAID NAS, Raspberry Pis, and a fiber link to a detached shop building.

This is a public copy of a private repo, updated from it by hand. IP addresses, MAC addresses, the state bucket and a few names in it are placeholders. Hardware inventory, BIOS settings and raw planning notes stay private. Issue numbers (#N) refer to the private repo's issues.

## What's here

- **[Network plan](docs/network-plan.md):** topology, storage, VLAN plan, and the Kubernetes learning cluster
- **[Rebuild plan](docs/rebuild-plan.md):** rebuilding the whole network from zero, with every box installed from code, built behind the existing router and cut over once
- **[Decision records](docs/decisions/):** each significant choice, the options weighed, and why
  - [015: Home Assistant on `lan` and `iot`](docs/decisions/015-home-assistant-on-lan-and-iot.md), a second NIC instead of an mDNS repeater
  - [013: Proxmox Backup Server on the NAS](docs/decisions/013-proxmox-backup-server-on-nas.md), deduplicated backups that suit SnapRAID
  - [012: Out-of-band access](docs/decisions/012-out-of-band-access.md), Intel AMT on the MS-01 and a JetKVM on the NAS
  - [010: Rebuild from zero](docs/decisions/010-rebuild-from-zero.md), a parallel build with unattended installs
  - [011: NAS on plain Debian with Ansible](docs/decisions/011-nas-on-debian-with-ansible.md), replacing OpenMediaVault
  - [009: IP addressing plan](docs/decisions/009-ip-addressing-plan.md), a /24 per VLAN with the VLAN ID in the address
  - [006: Config as code with Ansible and OpenTofu](docs/decisions/006-config-as-code-tooling.md), with encrypted S3 remote state
  - [005: Dedicated X710 NIC passed through to OPNsense](docs/decisions/005-opnsense-dedicated-x710.md)
- **[Runbooks](docs/runbooks/):** backup, restore, and a fallback path written before the router cutover
- **Code**, none of it run on the real hosts yet except the state bucket:
  - [`ansible/`](ansible/playbooks/README.md): the playbook that sets up the Proxmox host (network, ZFS mirror, PCI mapping, a limited account for OpenTofu)
  - [`terraform/`](terraform/proxmox/README.md): OpenTofu for the VMs, and for the [encrypted S3 state bucket](terraform/bootstrap/README.md) with a least-privilege AWS permission set
  - [`install/`](install/README.md): the unattended Proxmox install
  - [`network/`](network/): VLANs and fixed addresses, read by both Ansible and OpenTofu
  - [`lint.yml`](.github/workflows/lint.yml): the checks that run on every pull request
- **[Services](docs/services.md):** what's running today
- **[Ideas](docs/ideas.md):** CI/CD and DevOps learning projects queued up next

## Status

- **Built:** Proxmox VE on a Minisforum MS-01, X710-DA2 tested and passed through to a test OPNsense VM, Sodola 10G core switch racked with a GS308 management switch, NAS hardware refreshed (new PSU and OS drive) and waiting to be rebuilt on Debian with mergerfs and SnapRAID
- **Written, not run on the real host yet:** the unattended Proxmox install, an Ansible playbook for the host, and OpenTofu definitions for the OPNsense, Home Assistant and Windows VMs, with encrypted state in S3
- **Next:** the [rebuild](docs/rebuild-plan.md): the remaining install files and the OPNsense playbook, then the switch, Proxmox and OPNsense with VLANs built behind the existing router, one cutover
- **Planned:** Talos Kubernetes cluster with Cilium and Argo CD, real TLS with cert-manager, PR-driven OpenTofu with a self-hosted runner and OIDC to AWS, Prometheus/Loki/Grafana, SSO and OpenBao, off-site backups

## How it's run

Every change goes through a branch and pull request, and GitHub Actions checks each one: linters for Markdown, YAML, Ansible and shell, `tofu validate`, links between files, and a secret scan. Nothing is applied from CI. Decisions are written down before they're built, and recovery steps are written down before the change that needs them.
