# 005 — Dedicated X710-DA2 passed through to OPNsense

**Status:** Accepted (bought 2026-11-29) · supersedes the bridge design in [002](002-opnsense-vm-on-proxmox.md) · host networking amended by [007](007-proxmox-management-on-2g5.md)

## Context

Decision 002 put OPNsense on VirtIO bridges sharing the MS-01's onboard SFP+ ports with Proxmox. The options were compared in [ideas.md](../ideas.md) (MS-01 PCIe slot deep dive): A) bridges, B) pass through the onboard X710 and run the host on 2.5GbE, C) add a card and pass it through. The plan was A first, measure, then B, then C if needed. A Cyber Monday price changed the timing.

## Decision

Option C: a 10Gtek X710-DA2 (Intel X710-BM2, low-profile bracket) at $109.99, passed through to the OPNsense VM.

- `ixl0`: WAN, from the 6Com media converter via the existing short DAC
- `ixl1`: LAN, to Sodola port 5 (first SFP+ port)
- Onboard SFP+ 0: Proxmox host + other VMs (`vmbr0`), to the switch. Onboard SFP+ 1 spare. Amended by [007](007-proxmox-management-on-2g5.md): management moves to the 2.5GbE `nic0`, and guests use `vmbr1` on this port

## Consequences

- Internet traffic never touches the Proxmox host; OPNsense uses the native `ixl` driver and offloads
- Proxmox keeps a 10G link of its own (unlike option B's 2.5G)
- The VM is tied to this hardware (no migration; fine on one node). Needs a clean IOMMU group
- Skips the "measure first" step. Optionally benchmark VirtIO bridges first for comparison (#11)
- Same chip family as the onboard ports, so one driver to learn
- Uses all three DACs; no spare DAC
