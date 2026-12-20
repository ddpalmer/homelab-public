# 011 — NAS on plain Debian, configured by Ansible (no OMV)

**Status:** Accepted · 2026-12-03 · replaces OpenMediaVault in [001](001-omv-mergerfs-snapraid.md) (mergerfs + SnapRAID stay) · amends the OMV section of [006](006-config-as-code-tooling.md#omv). Applied in the [rebuild](../rebuild-plan.md), Phase 4

## Context

Decision 001 put OpenMediaVault on the XPS 8910 so the NAS would be a recognizable, homelab-standard setup. Decision 006 then left OMV GUI-managed, because OMV keeps its own settings database and regenerates Samba, NFS, SMART and cron files from it with Salt. Files that Ansible changes get overwritten on the next "Apply", and there's no mature Ansible collection for it.

That made the NAS the one box that couldn't be rebuilt from the repo. I found web-only management to be an anti-pattern in practice, and the [rebuild](../rebuild-plan.md) installs every box from code.

## Decision

- **Debian 13 netinst** on a new M.2 NVMe SSD (the 840 PRO was retired 2026-12-06, #79), installed with a preseed file from [`install/`](../../install/).
- **Ansible configures everything:** the network (`enp2s0` `mgmt`, `enp3s0` `servers`, `enp3s0.30` `storage`), mergerfs, SnapRAID, Samba, NFS, smartd, SSH hardening, and Docker Compose for the stacks in `services/`.
- **Storage layout unchanged from 001:** each 8TB drive formatted on its own, three pooled with mergerfs, one SnapRAID parity, no ZFS or mdadm over USB.
- **SnapRAID v14 or newer with its daemon** for scheduled sync, scrub and alerts, as [Perfect Media Server](https://perfectmediaserver.com/02-tech-stack/snapraid/) now recommends **(verify the version when pinning)**.
- **Starting point:** [muffins-awesome-nas-stack](https://github.com/monstermuffin/muffins-awesome-nas-stack), an Ansible role for this exact stack on Debian 12/13. Read it, then decide whether to use it as a dependency or write a smaller role.

## Why

- **The whole NAS lives in the repo.** A rebuild is a preseed install plus one playbook run, with nothing to click through.
- **It's still homelab-standard.** mergerfs + SnapRAID on plain Debian is the "Perfect Media Server" stack, and its author manages it with Ansible. Other homelabbers recognize it, and published Ansible roles exist.
- **Better DevOps practice.** The skills are Linux, Ansible, systemd, Samba/NFS and monitoring, which carry over to any server, not one NAS distribution's GUI.
- **Opens other options.** Proxmox Backup Server installs on plain Debian, which helps settle where Proxmox backups live (#5).

## Tradeoffs

- **No storage web UI.** Disk health, SnapRAID status and free space must show up in monitoring (#16): Scrutiny for SMART history, the SnapRAID daemon's web UI, and Grafana.
- **More to write.** Shares, users and SMART schedules become Ansible tasks instead of forms.
- **Runbook change.** The OMV backup and restore runbook was deleted 2026-12-20, because the OMV OS disk is retired and won't be restored. The restore path becomes "reinstall and run the playbook", which needs its own runbook, written with the NAS playbook in Phase 4. Three points carry over:
  - Unplug the USB drives while installing the OS, so the installer can't touch a data disk.
  - Run `snapraid diff` before the first `sync` after a rebuild. If a disk didn't mount, a sync records its files as deleted.
  - Losing the OS disk doesn't lose data: each data disk is a plain filesystem that any Linux can mount.
- **OMV plugins go away:** `writecache` (#3), `backup`, `compose` and `nut` are replaced by their plain Debian equivalents (NUT for #13 via Ansible).
