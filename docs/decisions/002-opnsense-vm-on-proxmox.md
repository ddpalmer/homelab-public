# 002 — OPNsense as a VM on the MS-01

**Status:** Accepted, NIC design superseded by [005](005-opnsense-dedicated-x710.md) · 2026-11

## Context

The ISP provides 7 Gbps through a standalone ONT. The MS-01 has two 10G SFP+ ports. The eero Max 7 units currently act as the router.

## Decision

- OPNsense runs as a Proxmox VM. WAN goes through `vmbr1` on SFP+ 0 (no host IP); LAN goes through VLAN-aware `vmbr0` on SFP+ 1, trunked to the core switch.
- VirtIO NICs with multiqueue, instead of PCIe passthrough, so Proxmox can share the LAN port.
- ONT → 6Com media converter → DAC → MS-01, which avoids a 10GBASE-T module in the MS-01.
- eeros move to bridge mode behind OPNsense.

## Consequences

- Rebooting Proxmox or the MS-01 takes the internet down. Plan maintenance accordingly and keep an OPNsense config backup.
- Routing between VLANs uses MS-01 CPU, so heavy flows (NAS ↔ Proxmox backups) should stay on the same VLAN.
