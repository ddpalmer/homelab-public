# 001 — OpenMediaVault with mergerfs + SnapRAID for the NAS

**Status:** Accepted (implemented) · 2026-11 · OpenMediaVault replaced by plain Debian + Ansible in [011](011-nas-on-debian-with-ansible.md); the mergerfs + SnapRAID layout stands

## Context

The Dell XPS 8910 becomes a dedicated NAS/backup target. Bulk storage is 4× 8TB drives in an external USB-C JBOD. The workload is file shares and backups, with no media server.

## Decision

- OpenMediaVault (Debian-based) on a Samsung 840 PRO SSD.
- Each 8TB drive is formatted on its own (ext4). Three are pooled with mergerfs (~24TB); the fourth is SnapRAID parity.
- No ZFS or mdadm across USB-attached drives.

## Consequences

- A USB disconnect affects individual drives, not a striped array. Data on surviving drives stays readable.
- Parity is only as fresh as the last sync, so this fits mostly-static data (archives, laptop images). It's weaker for constantly rotating files (see #5 on where Proxmox backups live).
- Single-parity protection: one drive failure is recoverable.
