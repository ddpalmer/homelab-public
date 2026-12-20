# 010 — Rebuild from zero: a parallel build behind the eero, every box installed from code

**Status:** Accepted · 2026-12-03 · replaces the migration steps in [007, Applying it](007-proxmox-management-on-2g5.md#applying-it) and [009, Applying it](009-ip-addressing-plan.md#applying-it) · amends the bootstrap in [006](006-config-as-code-tooling.md#bootstrap-by-hand-first-then-code). Plan: [rebuild-plan.md](../rebuild-plan.md)

## Context

The migration plan changes a live network in place: OPNsense takes over the flat 10.20.4.0/22 from the eero (#11), then each VLAN migrates one at a time (#12), and every host is renumbered twice. Proxmox management moves from `nic2` to `nic0` on a running host (decision 007).

Nothing on Proxmox, the NAS or the Pis needs saving (2026-12-03): Home Assistant was never configured, the Windows 11 VM is being rebuilt anyway (#27), and the NAS holds no data worth keeping. That makes a clean rebuild cheaper than a migration.

## Decision

- **Build in parallel, cut over once.** The eero stays the live router until the end. Its LAN is carried on the Sodola as a temporary staging VLAN 99, and OPNsense's WAN takes a DHCP lease from it, so the new network is built and tested behind the eero (double NAT). One cable swap at the cutover makes OPNsense live. VLAN 99 is deleted then and never goes in [`network/vlans.yaml`](../../network/vlans.yaml).
- **Every host installs at its final address** from [`network/hosts.yaml`](../../network/hosts.yaml). The flat 10.20.4.0/22 is retired at the cutover instead of after a migration.
- **Unattended installs from files in the repo**, under a new [`install/`](../../install/) folder: a Proxmox `answer.toml` for the automated installer (PVE 8.2+), a Debian preseed for the NAS, and cloud-init `user-data` and `network-config` for the Pis (Raspberry Pi OS Trixie images from 2025-11-24 on). Ansible or OpenTofu takes over after first boot.
- **OpenTofu creates the OPNsense and Home Assistant VMs from the start**, instead of building them by hand and importing them later (decision 006 bootstrap). The X710 passthrough test (#20) stays manual, and so does the short OPNsense console install.
- **Packer comes later** (Phase 7), for a Debian cloud-init template and the Windows 11 VM. Nothing in the network build needs it: OPNsense has no cloud-init, and Home Assistant and Talos ship their own images.

## Why

- **One short outage instead of several.** The household loses internet only at the cable swap, about 30–60 minutes. Every other phase takes down a box nobody depends on yet.
- **Tested before it's live.** VLANs, DHCP, firewall rules and DNS can all be checked from a laptop behind the eero before anyone notices.
- **No double work.** No second renumbering, no reservations to move, no live management-port migration on the Proxmox host.
- **Rebuildable by design.** If every box installs from the repo, a dead disk or a bad upgrade is a reinstall, and the restore path gets exercised for real.

## Tradeoffs

- **One bigger cutover.** WAN, VLANs, DHCP and the eero bridge mode all change at once. Mitigated by testing everything behind the eero first, and the [eero fallback runbook](../runbooks/eero-fallback.md) stays the rollback. With VLANs, the fallback restores Wi-Fi internet only; wired VLANs keep working locally without internet.
- **Double NAT while staging.** OPNsense's WAN sits on RFC 1918 space, so "Block private networks" on WAN must be off until the cutover and on again after it.
- **OpenTofu on the critical path.** A provider bug can stall the router build. Acceptable because the eero is still live while it happens.
- **More code before any hardware moves.** Phase 0 is mostly writing and linting playbooks and install files.

## Applying it

The phases, verification and rollback for each step are in [rebuild-plan.md](../rebuild-plan.md). The X710 test (#20) comes first because of the return window.
