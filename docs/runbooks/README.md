# Runbooks

Step-by-step procedures for restoring service when something breaks. Written before the OPNsense cutover (#11), because that change makes a single VM the path to the internet.

| Runbook | Use it when |
| --- | --- |
| [eero fallback](eero-fallback.md) | OPNsense or the MS-01 is down and you need the internet back **now** |
| [OPNsense backup and restore](opnsense-backup-restore.md) | Before risky changes, and to rebuild or roll back the router |
| [OMV backup and restore](omv-backup-restore.md) | Before OMV upgrades, and to rebuild the NAS OS disk |

## Keep an offline copy

These files live on GitHub, which you can't reach when the router is down. Keep a copy somewhere that doesn't need the internet:

- A clone on the laptop (`D:\src\homelab`), pulled after every runbook change
- A printed copy of [eero fallback](eero-fallback.md) taped inside the rack door

## Conventions

- **Order of preference when the internet is down:** fix in place (minutes) → restore OPNsense from backup (tens of minutes) → eero fallback (about 10 minutes, loses OPNsense features). If people in the house need the internet and the fix isn't obvious, fall back first and debug later.
- Steps marked **(verify)** haven't been tested on this hardware yet. Run each runbook once as a drill and remove the marks as you confirm them.
- Backups contain secrets (password hashes, keys). They never go in git. See [Backup storage](#backup-storage).

## Backup storage

| What | Where | Copies |
| --- | --- | --- |
| OPNsense `config.xml` (encrypted) | NAS `archive` share, `opnsense/` | Plus one on the laptop, plus the local history inside OPNsense |
| OMV OS disk backup (backup plugin) | NAS mergerfs pool, `omv-backup/` | Plus the latest one copied to the laptop |
| Proxmox backup of the OPNsense VM | Proxmox Backup Server on the NAS ([decision 013](../decisions/013-proxmox-backup-server-on-nas.md)) | One, until off-site copies exist (#61) |

A backup that only lives on the box it protects isn't a backup. The OMV backup sits on the NAS's own pool, so it survives an OS disk failure (the common case) but not losing the whole NAS. The laptop copy covers that.
