# 013 — Proxmox backups go to Proxmox Backup Server on the NAS

**Status:** Accepted · 2026-12-04 · settles #5 · builds on [011](011-nas-on-debian-with-ansible.md) (plain Debian on the NAS) · settles the backup-job owner left open in [006](006-config-as-code-tooling.md#proxmox-details). Applied in the [rebuild](../rebuild-plan.md), Phases 4 and 7a

## Context

Proxmox needs somewhere to write VM backups. The planning history gave two answers (the mergerfs pool, then the 1TB SanDisk), and neither fits well:

- **SnapRAID is built for mostly-static data.** Parity is only as fresh as the last sync, and files that change or disappear between syncs weaken what parity can recover on the other disks ([001](001-omv-mergerfs-snapraid.md)). A rotating set of multi-gigabyte `vzdump` archives rewrites a lot of data every night.
- **The SanDisk has no redundancy,** and it's already the fast volume for active files and finance-app backups.

Decision 011 moved the NAS to plain Debian, which made a third option possible: Proxmox Backup Server (PBS) installed as packages on the NAS itself.

Options weighed:

| Option | Space use | Redundancy | Notes |
| --- | --- | --- | --- |
| `vzdump` files in a pool folder excluded from SnapRAID | Full archive per backup, compressed | None | Simplest: an NFS share and a Proxmox backup job. A dead disk loses every backup on it |
| `vzdump` to the 1TB SanDisk, plus a copy to the pool | Full archive per backup, twice | The pool copy (same SnapRAID problem) | Fast restores. Eats the fast volume and needs a copy job |
| **Proxmox Backup Server on the NAS** | Deduplicated chunks; incremental backups | SnapRAID over immutable chunks | Verify jobs, client-side encryption, sync to a second PBS or S3 later. One more service to run |

## Decision

- **Proxmox Backup Server on the NAS,** installed from Proxmox's `pbs-no-subscription` repository on the Debian 13 base from 011. PBS 4.0 is built on Debian 13 ([release notes](https://proxmox.com/en/about/company-details/press-releases/proxmox-backup-server-4-0)), so the packages match the OS.
- **No NFS share for backups.** Proxmox adds the NAS as a `pbs` storage at `10.20.30.11:8007`, so backup traffic runs at 10G over storage VLAN 30 ([007](007-proxmox-management-on-2g5.md)). The `proxmox-backups` NFS share is dropped. The PBS web UI listens on `mgmt` (10.20.10.11) like the NAS's other admin UIs.
- **Datastore on one 8TB data disk, outside the mergerfs pool path (proposed, confirm before Phase 4).** PBS supports `ext4`, `xfs` or ZFS for a datastore ([Backup Storage](https://pbs.proxmox.com/docs/storage.html)), not a FUSE file system like mergerfs, and its garbage collection relies on `atime` updates. Pointing the datastore straight at one disk's own file system avoids both questions. That disk stays in SnapRAID: chunks are written once and never changed, so the nightly churn is new chunks plus whatever garbage collection removes.
- **Order the nightly jobs:** Proxmox backup, then PBS prune and garbage collection, then `snapraid sync`, so parity covers the finished datastore.
- **Starting retention:** keep-daily 7, keep-weekly 4, keep-monthly 6 (a starting point; tune once real sizes are known). A weekly verify job checks chunk checksums.
- **Client-side encryption on,** with the key in sops and a paper copy. Off-site copies (#61) then never hold readable VM disks.
- **Ansible owns all of it:** the PBS install, datastore, users and API tokens, prune and verify jobs (through `proxmox-backup-manager` if no maintained collection fits, **verify**), plus the `pbs` storage and backup jobs on the Proxmox host (`pvesm` and `pvesh`). OpenTofu keeps owning only VM definitions.

## Why

- **Deduplication and incremental backups.** After the first full backup, PBS sends only changed blocks (dirty bitmaps for running VMs) and stores each unique chunk once. 30 days of VM backups is estimated at 0.3–0.6 TB with deduplication ([ideas](../ideas.md#reciprocal-off-site-backups-with-a-family-member)), a small slice of one 8TB disk.
- **It's the SnapRAID-friendly option.** Immutable chunks look like the mostly-static data SnapRAID is designed for. Rewritten `vzdump` archives don't.
- **Detect and repair.** PBS verify jobs find corrupted chunks, and a SnapRAID scrub or fix can repair them from parity. Neither tool does both.
- **Room to grow.** PBS can pull-sync to a second PBS (the family-member idea) and, since 4.0, use an S3 bucket as a datastore. Both are paths for the off-site leg in Phase 7h.
- **Enterprise skill.** PBS is how Proxmox shops run backups; datastores, prune schedules, verify jobs and encrypted sync are the same concepts as commercial backup products.

## Tradeoffs

- **Backups share a box with the data they protect.** A dead NAS takes the backups with it until off-site copies exist (#61). Restoring any VM also needs PBS running, so the NAS rebuild comes before VM restores. The [OPNsense runbook](../runbooks/opnsense-backup-restore.md)'s `config.xml` path doesn't depend on either.
- **One disk holds every backup.** SnapRAID can rebuild it, but only up to the last sync. A disk failure mid-day loses that day's backups.
- **Another service on the NAS.** PBS uses RAM and CPU during backups and verify jobs (fine on 32GB) and adds a web UI and an API port to firewall and patch. It's not in Debian's own repositories, so updates come from Proxmox's repository.
- **No Proxmox subscription.** The no-subscription repository gets updates before the enterprise one, and the UI shows a nag dialog.
- **Restores need the encryption key.** Lose the key and the encrypted backups are unreadable. Keep it in two places outside the NAS.

## Applying it

Steps and checks live in #68. Phase 4 of the [rebuild plan](../rebuild-plan.md) formats the datastore disk and keeps it out of the pool path (#55). Phase 7a installs PBS, creates the datastore and jobs, and adds the storage to Proxmox. Then run one backup and one restore of a test VM, and record the result in the runbooks.
