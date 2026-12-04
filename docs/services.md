# Services and VMs

What is actually running today, and where. Hardware inventory and fixed IPs are kept private. The design is in [`network-plan.md`](network-plan.md).

`TODO` marks a value not yet collected. Gathering them is tracked in #24.

**Status key:** **Running** = in use today. **Built** = exists but not in service. **Planned** = has an issue, not built yet.

## Proxmox VE on `mycroft` (Minisforum MS-01)

Read VMIDs and sizing with `qm list` and `qm config <vmid>` on the host.

| VMID | Name | OS | Role | Status | vCPU / RAM / Disk | IP | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 102 | `homeassistant` | Home Assistant OS | Home automation | Running | TODO / 4 GiB / 32 GiB | 10.20.4.45 | On `vmbr0` today; moves to the guest bridge `vmbr1` with [decision 007](decisions/007-proxmox-management-on-2g5.md). Moves to the IoT VLAN once #12 lands |
| 101 | `Win11` | Windows 11 | Shared desktop for the finance app | Built, stopped (partly configured, no boot disk) | TODO / 16 GiB / none | None yet | Being rebuilt from scratch on Windows 11 Pro (#27). App data stays inside the VM, never opened over a share; finance-app auto-backups go to an SMB share on the NAS (#4) |
| — | `opnsense` | OPNsense | Router / firewall, DHCP | Planned | — | Decided in #11 | X710-DA2 passed through (`ixl0` WAN, `ixl1` LAN). Goes live at the cutover (#11). Consider pinning to P-cores |

Nothing else is on Proxmox yet (`qm list`, 2026-11-30).

**Backups:** vzdump target not decided yet (#5).

## OpenMediaVault on `openmediavault` (Dell XPS 8910)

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
| eero Max 7 #1 "Basement" | Running, **router mode** | DHCP server and gateway today. Switches to bridge mode at #11 |
| eero Max 7 #2 "Hallway" | Running, mesh node | Wireless backhaul until the Cat6 run (#18) |
| Sodola SL-SWTGW2C48NS | Installed 2026-12-02. Password changed, management IP 10.20.10.2 (2026-12-03) | Firmware 1.1.1.34 (latest). [Port map and management settings](network-plan.md#sodola-port-map). Clock/NTP and VLANs still to do (#17) |

## Raspberry Pis

| Host | Service | Status | Issue |
| --- | --- | --- | --- |
| Pi 3B+ (`pihole2`) | Secondary Pi-hole | Planned | #10 |
| Pi 4 | Uptime Kuma, then Prometheus + Grafana | Planned | #16 |
