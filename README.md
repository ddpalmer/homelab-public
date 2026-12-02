# homelab

Design docs, decision records, and runbooks for my home network and homelab: a Proxmox host running an OPNsense router VM, an OpenMediaVault NAS, Raspberry Pis, and a fiber link to a detached shop building.

This is a public copy of a private repo. Hardware inventory, DHCP reservations, and raw planning notes stay private, and IP addresses here are placeholders. Issue numbers (#N) refer to the private repo's issues.

## What's here

- **[Network plan](docs/network-plan.md):** topology, storage, VLAN plan, and the Kubernetes learning cluster
- **[Decision records](docs/decisions/):** each significant choice, the options weighed, and why
  - [006: Config as code with Ansible and OpenTofu](docs/decisions/006-config-as-code-tooling.md), with encrypted S3 remote state
  - [005: Dedicated X710 NIC passed through to OPNsense](docs/decisions/005-opnsense-dedicated-x710.md)
- **[Runbooks](docs/runbooks/):** backup, restore, and a fallback path written before the router cutover
- **[Services](docs/services.md):** what's running today
- **[Ideas](docs/ideas.md):** CI/CD and DevOps learning projects queued up next

## Status

- **Built:** Proxmox VE on a Minisforum MS-01, Home Assistant VM, OpenMediaVault NAS with mergerfs and SnapRAID, X710-DA2 installed for passthrough
- **In progress:** OPNsense cutover, then Ansible and OpenTofu config as code
- **Planned:** Talos Kubernetes cluster with Cilium and Argo CD, Prometheus and Grafana monitoring, self-hosted CI runner with OIDC to AWS

## How it's run

Every change goes through a branch and pull request, with markdownlint on each commit. Decisions are written down before they're built, and recovery steps are written down before the change that needs them.
