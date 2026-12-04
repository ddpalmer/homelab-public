# 008 — Netgear access switch for the 1G devices on the servers VLAN

**Status:** Superseded by [009](009-ip-addressing-plan.md) · 2026-12-03 (was: planned, risk accepted by the owner). 009 moves the GS305 to Sodola port 1 as a management switch, so the Pi no longer shares L2 with NAS management

## Context

All four Sodola RJ45 ports are in use (port map in [network-plan.md](../network-plan.md#sodola-port-map)). Two of them carry 1G devices that don't need a 10G port: the Pi 3B+ `pihole2` (port 2) and the NAS's onboard 1GbE (`enp2s0`, port 3), which stays as a NAS management/fallback port. eero #1 needs a 10G RJ45 port at the OPNsense cutover (#11). The alternatives were the SM5310-T module in an SFP+ port, or retiring the NAS's onboard port.

A spare unmanaged Netgear GS305 (5-port gigabit) is on hand (inventory kept private).

## Decision

- Put a Netgear GS305 in the rack as a 1G access switch. Its uplink goes to Sodola port 2; the Pi 3B+ and the NAS onboard 1GbE plug into it.
- Sodola port 3 frees up for eero #1 (on one of its 10G ports).
- Both devices sit untagged on the **servers VLAN**. Today that is the flat untagged LAN; its final ID comes with the VLAN plan (#12). When VLANs land, Sodola port 2 becomes an access port: servers VLAN untagged, nothing tagged.
- The Netgear's power adapter goes on the UPS. Both Pi-holes are meant to keep DNS up during outages, and the Pi is only reachable through this switch.

## Accepted risk

**The concern (minor):** Pi-hole must be reachable from every client VLAN, because every client uses it for DNS. That makes it the most exposed box on the servers VLAN. On a shared L2 segment, a compromised Pi-hole can reach NAS management (OMV web UI, SSH) directly without going through OPNsense. A VLAN boundary would have put a firewall in that path.

**Why it's minor here:**

- The primary Pi-hole runs on the NAS itself (#9). Separating the secondary from the NAS doesn't change much.
- The NAS's 10G address is on the same VLAN anyway, so OMV has to be hardened against that segment regardless of which port the 1G link uses.

**Mitigations on the OMV side** (tracked in #6):

- SSH with keys only, no password or root login
- Restrict which networks can reach the OMV admin UI and SSH (host firewall rules; verify what OMV 8 supports natively)
- Keep the Pi-hole admin UI password-protected and the Pi patched (#10)

**Alternatives considered:**

- **Put both on a management VLAN.** Rejected: every client VLAN would need DNS allowed into the management VLAN, which defeats its purpose.
- **A managed (802.1Q) Netgear with separate VLANs per device.** The stricter option: the Pi and NAS management would each get their own VLAN, with OPNsense between them. Costs a purchase (the spares are unmanaged) and more VLAN work, for a small gain in this environment.

the owner considered this risk, accepted it for this environment, and chose this implementation.

## Consequences

- One more box and power adapter in the rack, and one more single point of failure for the Pi and the NAS 1G path. The NAS's 10G path doesn't depend on it.
- **NAS addressing:** the onboard port and the TX401 (`enp3s0`) end up in the same subnet. Two separate IPs in one subnet cause asymmetric routing and ARP confusion. Either bond them active-backup in OMV (TX401 primary, one IP, the 1G port as a failover path) or leave the onboard port without an IP. Decide in #2.
- Don't connect the Netgear to the Sodola twice. An unmanaged switch doesn't run STP, so a second uplink makes a loop.
- An unmanaged switch passes VLAN tags through as-is. The Sodola access port (untagged only) is what keeps devices on it out of other VLANs.
