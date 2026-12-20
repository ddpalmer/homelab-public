# Services and VMs

What is actually running today, and where. Hardware inventory and fixed IPs are kept private. The design is in [`network-plan.md`](network-plan.md).

`TODO` marks a value not yet collected. Gathering them is tracked in #24.

**Status key:** **Running** = in use today. **Built** = exists but not in service. **Planned** = has an issue, not built yet.

## Proxmox VE on `pve` (Minisforum MS-01)

Read VMIDs and sizing with `qm list` and `qm config <vmid>` on the host.

| VMID | Name | OS | Role | Status | vCPU / RAM / Disk | IP | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 102 | `homeassistant` | Home Assistant OS | Home automation | Planned | 2 / 4 GiB / 32 GB | 10.20.50.30, 10.20.60.30 | The old VM 102 (never configured) was deleted 2026-12-04. OpenTofu recreates it on `vmbr1` with NICs on `lan` and `iot` in rebuild Phase 3 ([decision 015](decisions/015-home-assistant-on-lan-and-iot.md)) |
| 101 | `win11` | Windows 11 Pro | Shared desktop for the finance app | Planned | 4 / 8 GiB / 100 GB | 10.20.50.31 | The old VM 101 was deleted 2026-12-04. Rebuilt from scratch on Windows 11 Pro (#27). App data stays inside the VM, never opened over a share; finance-app auto-backups go to an SMB share on the NAS (#4) |
| 100 | `opnsense` | OPNsense | Router / firewall, DHCP | Planned | 4 / 8 GiB / 64 GB | Decided in #11 | X710-DA2 passed through (`ixl0` WAN, `ixl1` LAN). Goes live at the cutover (#11). Pinned to P-cores by Ansible. Defined in [`terraform/proxmox/`](../terraform/proxmox/) |

No VMs are on Proxmox now: Win11 (101) and Home Assistant (102) were deleted on 2026-12-04, ahead of the rebuild.

**Backups:** none yet. VM backups go to Proxmox Backup Server on the NAS once it's built in rebuild Phase 7a ([decision 013](decisions/013-proxmox-backup-server-on-nas.md)).

## OpenMediaVault on `nas` (Dell XPS 8910)

**Offline since 2026-12-04**, waiting for its rebuild as plain Debian + Ansible (rebuild Phase 4, decision 011). The table shows its last running state. Nothing on it needed saving.

| Service | Status | Notes |
| --- | --- | --- |
| OMV (web UI, SMART) | Running | Version 8.8.0-2 (upgraded 2026-11-30). 10.20.4.32. Hardening in #6 |
| mergerfs pool (3× 8TB) | Running | `epmfs`/`mfs`, 50G minimum free |
| SnapRAID (1× 8TB parity) | Running, manual | Scheduled sync/scrub and SMART alerts in #7 |
| SMB / NFS shares | Planned | #4 |
| Docker Compose + primary Pi-hole | Planned | #9. Stack will live in `services/pihole/` |
| NUT (UPS) | Planned | #13 |

## Network devices

| Device | Status | Notes |
| --- | --- | --- |
| eero Max 7 #1 | Running, **router mode** | DHCP server and gateway today. Switches to bridge mode at #11 |
| eero Max 7 #2 | Running, mesh node | Wireless backhaul until the Cat6 run (#18) |
| Sodola SL-SWTGW2C48NS | Installed 2026-12-02. Password changed, management IP 10.20.10.2 (2026-12-03) | Firmware 1.1.1.34 (latest). [Port map and management settings](network-plan.md#sodola-port-map). Clock/NTP and VLANs still to do (#17) |

## Raspberry Pis

| Host | Service | Status | Issue |
| --- | --- | --- | --- |
| Pi 3B+ (`pihole2`) | Secondary Pi-hole | Planned | #10 |
| Pi 4 | Uptime Kuma, then Prometheus + Grafana | Planned | #16 |
