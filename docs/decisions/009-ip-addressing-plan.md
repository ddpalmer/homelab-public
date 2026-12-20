# 009 — IP addressing plan: a /24 per VLAN, fixed ranges, and a management switch

**Status:** Accepted · 2026-12-03 · supersedes [008](008-netgear-access-switch-for-1g.md) (Netgear placement) · amends [007](007-proxmox-management-on-2g5.md) (storage VLAN addresses, `nic0` link speed) · seeds #12 · the migration order in Applying it is replaced by the parallel build in [010](010-rebuild-from-zero.md) · the GS305 management switch becomes a GS308 in [012](012-out-of-band-access.md) · Home Assistant gains a `lan` address and Win11 moves to .31 in [015](015-home-assistant-on-lan-and-iot.md)

## Context

The existing fixed IPs weren't planned. They are whatever the eero handed out on its flat default subnet, later claimed as reservations. The OPNsense cutover (#11) and the VLAN plan (#12) are the moment to replace them with a scheme you can read at a glance.

The NAS also has two ports (onboard 1GbE `enp2s0`, TX401 10G `enp3s0`). Decision 008 put the 1G port on an unmanaged Netgear with the Pi 3B+, on the servers VLAN, which forces both NAS ports into one subnet (bond or leave one unaddressed). The goal here is the same split as the Proxmox host: management (SSH and any admin UI) on 1G, data and storage on 10G. No managed RJ45 switch is coming soon, so the split has to work with the unmanaged GS305s on hand.

## Decision

### Subnets: `10.20.<VLAN>.0/24`

The VLAN ID is the third octet, so an address tells you its VLAN. Source of truth: [`network/vlans.yaml`](../../network/vlans.yaml).

| VLAN | Name | Subnet | Routed | What lives here |
| --- | --- | --- | --- | --- |
| 10 | `mgmt` | 10.20.10.0/24 | Yes, admin access only | OPNsense, Sodola management, Proxmox host UI/SSH, NAS UI/SSH, Pi 4 monitoring |
| 20 | `servers` | 10.20.20.0/24 | Yes | NAS data (SMB/NFS for clients), both Pi-holes |
| 30 | `storage` | 10.20.30.0/24 | **No** (no gateway) | Proxmox host ↔ NAS only (decision 007) |
| 40 | `cameras` | 10.20.40.0/24 | Local only, no internet | Cameras, NVR |
| 50 | `lan` | 10.20.50.0/24 | Yes | eeros and every Wi-Fi client (eero can't tag), laptops, printer, Win11 VM |
| 60 | `iot` | 10.20.60.0/24 | Yes, restricted | Wired IoT, Home Assistant |
| 70 | `shop` | 10.20.70.0/24 | Yes, restricted | 3D printers, CNC (reachable from `lan`, can't reach it) |
| 80 | `lab` | 10.20.80.0/24 | Yes | Kubernetes cluster (#19) and experiments |

VLAN 1 (the switch default) carries nothing in the final design.

> **Note:** the addresses in this public copy are placeholders. `10.20.` stands in for the real prefix, so the reasoning below is about which private range to pick, not about 10.20 itself.

**Choosing the private range:**

- **Avoid 10.0.0.0/8 if you use a work VPN or Kubernetes.** Corporate VPNs often route all of 10/8, and Kubernetes defaults live there too (Talos pods 10.244.0.0/16, services 10.96.0.0/12). A home LAN inside 10/8 risks overlaps when you're on a work VPN at home or running the cluster.
- **172.16.0.0/12 collides with Docker.** Docker's default bridge is 172.17.0.0/16 and new Compose networks take 172.18+.
- **Avoid the third octets everyone uses (`.0.x` and `.1.x`).** Those are what hotels, coffee shops and other people's routers use. Remote access (Tailscale or WireGuard, see [ideas](../ideas.md#remote-access-from-outside-the-house-tailscale-vs-wireguard)) breaks when the far side uses the same subnet. Third octets of 10–80 (the VLAN IDs) stay clear of those.
- **A /24 per VLAN** is plenty (254 hosts) and every boundary falls on a dot, which keeps firewall rules readable.

### Ranges inside every /24

| Range | Use | How it's assigned |
| --- | --- | --- |
| `.1` | OPNsense (gateway) | Static. Absent on non-routed VLANs |
| `.2`–`.9` | Network gear: switches, APs | Static (switches) or reservation (eeros) |
| `.10`–`.29` | Physical hosts | **The same last octet in every VLAN the host touches** |
| `.30`–`.99` | VMs, containers, fixed-address devices | Reservations, or static for anything DNS/DHCP depends on |
| `.100`–`.199` | DHCP pool | Dynamic |
| `.200`–`.249` | Virtual IPs (Kubernetes API and load balancer pools) | Owned by the software, never DHCP |
| `.250`–`.254` | Temporary and recovery (a laptop on a static IP) | By hand, never left in place |

**Static vs reservation.** Anything that has to work while OPNsense is down is static on the device: OPNsense itself, the switch, the Proxmox host, the NAS, and both Pi-holes. Everything else is a DHCP reservation, generated from `hosts.yaml`. Static addresses sit outside the DHCP pool, so they can't collide.

### Host numbers

| Host | `mgmt` (10) | `servers` (20) | `storage` (30) | `lan` (50) | `iot` (60) |
| --- | --- | --- | --- | --- | --- |
| OPNsense | .1 | .1 | — | .1 | .1 |
| Sodola switch | .2 | | | | |
| eero #1 | | | | .5 | |
| eero #2 | | | | .6 | |
| eero #3 (shop) | | | | .7 | |
| Proxmox host (MS-01) | .10 | | .10 | | |
| NAS | .11 | .11 | .11 | | |
| Secondary Pi-hole (Pi 3B+) | | .12 | | | |
| Pi 4 monitoring (#16) | .13 | | | | |
| Home Assistant VM | | | | .30 | .30 |
| Windows 11 VM | | | | .31 | |
| Printer | | | | .40 | |

OPNsense also takes `.1` on `cameras`, `shop` and `lab`. The primary Pi-hole shares the NAS's 10.20.20.11 through host networking ([decision 014](014-pihole-host-networking.md), #9). Clients get DNS from 10.20.20.11 and 10.20.20.12.

### NAS split: the Netgear becomes the management switch

Turn decision 008 around. Instead of a 1G access switch for the Pi and the NAS (servers VLAN), the GS305 becomes a **management switch** on Sodola port 1, untagged in VLAN 10:

| Sodola port | Before (008) | Now |
| --- | --- | --- |
| 1 | MS-01 `nic0` | **GS305 uplink, `mgmt` VLAN 10 untagged.** Behind it: MS-01 `nic0`, NAS `enp2s0`, Pi 4 monitoring, 2 spare (e.g., a laptop for recovery) |
| 2 | GS305 (Pi 3B+, NAS 1G) | Pi 3B+ directly, `servers` VLAN 20 untagged |
| 3 | eero #1 | eero #1, `lan` VLAN 50 untagged |
| 4 | NAS TX401 | NAS TX401: `servers` 20 untagged + `storage` 30 tagged |

NAS addressing:

| Interface | Link | Address | Default gateway | Carries |
| --- | --- | --- | --- | --- |
| `enp2s0` | 1G, via GS305 | 10.20.10.11/24 | No | SSH, admin UIs |
| `enp3s0` | 10G, Sodola port 4 | 10.20.20.11/24 | **Yes**, 10.20.20.1 | SMB/NFS for clients, Pi-hole, updates |
| `enp3s0.30` | 10G, tagged | 10.20.30.11/24 | No | Proxmox storage and vzdump |

SSH and any admin UI listen only on 10.20.10.11, the same pattern as the Proxmox binds in decision 007. On plain Debian ([decision 011](011-nas-on-debian-with-ansible.md)) that's a `ListenAddress` in sshd and a bind address per service, set by Ansible.

**Why this, not a bond or a managed switch:**

- **It's the real split, with no purchase.** Management lands in its own VLAN, behind OPNsense.
- **It removes 008's accepted risk.** The Pi-hole no longer shares L2 with NAS management. It sits on `servers`, where the NAS's data address is anyway.
- **Every device on the GS305 is a management interface.** An unmanaged switch is fine where everything plugged into it belongs to one VLAN. That's the rule for the spare unmanaged switches.
- **Same port count as 008.** Port 3 still frees up for eero #1.

**Tradeoffs:**

- **The Proxmox management link drops from 2.5G to 1G.** Since PR #41, NAS traffic uses storage VLAN 30 at 10G, so `vmbr0` only carries the UI, SSH, updates and ISO uploads. An 8 GB ISO upload takes about 70 s instead of 30 s. Decision 007's reason for `nic0` becomes "a separate port", not "2.5G".
- **The GS305 is a single point of failure for management.** If it dies, the UIs and SSH on both hosts are unreachable, but data, storage, DNS and routing keep working. Recovery is the console, or moving a cable to a Sodola port. Put it on the UPS.
- **The multi-homed routing trap.** The NAS answers routed clients (SMB from `lan`), so its default gateway has to be on `servers`. Admin traffic from `lan` to 10.20.10.11 would then arrive on `enp2s0` and leave on `enp3s0`. OPNsense sees half a conversation and drops it. **Fix: outbound NAT on OPNsense's `mgmt` interface** for admin traffic, so the NAS sees it coming from 10.20.10.1 and answers on the same port. This keeps the fix in OPNsense config (code) and the NAS simple. The alternative is source-based policy routing on the NAS. When this was decided, the NAS ran OpenMediaVault, which doesn't manage policy routing, so it would have fought decision 006. Decision 011's Ansible-managed Debian could do it, but the NAT rule is still the smaller change.
- **Rule of thumb for multi-homed hosts:** talk to a box on the address in your own subnet if it has one. The Pi 4 (on `mgmt`) checks the NAS at 10.20.10.11, and Proxmox mounts storage at 10.20.30.11. Hitting 10.20.20.11 from `mgmt` takes an asymmetric path for the same reason.
- **Laptops reach management only through OPNsense.** Wi-Fi is all on `lan`, so allow `lan` → `mgmt` UI/SSH from your laptop's reservation only, or later from the VPN.

**Options not taken:**

- **Bond (008 as written).** One IP on `servers` for UI, SSH and data, with the 1G port as an active-backup failover. Simplest, and no routing trap, but no management split, and the storage VLAN breaks during a failover (the GS305 path is access-only). Pick this if the NAT rule is more moving parts than you want.
- **Managed GS305E/GS308E-class switch.** A real 802.1Q trunk to a small switch would allow both VLANs on it. Ruled out: no managed RJ45 switch is coming soon.

### Sodola management address

Final: **10.20.10.2/24**, gateway 10.20.10.1, management VLAN 10. Set it from a laptop on 10.20.10.250/24 plugged into the management switch, since nothing else reaches `mgmt` until OPNsense routes it.

## Config as code

- `network/vlans.yaml`: VLANs, subnets, gateways, DHCP pools (#12).
- [`network/hosts.yaml`](../../network/hosts.yaml): one entry per host, with an address per VLAN, the MAC per interface, and `static` or `reservation`.
- Ansible (#32) reads both and writes OPNsense's VLAN interfaces, DHCP ranges and reservations, and Unbound host overrides. OPNsense 25.x has deprecated ISC DHCP for Dnsmasq or Kea ([OPNsense docs](https://docs.opnsense.org/manual/isc.html)); pick in #11.
- The Proxmox interfaces file, `pveproxy` and sshd binds take their addresses from `hosts.yaml` once Ansible templates them (#33).
- The Sodola stays GUI-managed; its settings are recorded in these files and in config backups. (The NAS was GUI-managed under OpenMediaVault when this was written; decision 011 moved it to Ansible.)

## Applying it

The original plan was an in-place migration: cut over to OPNsense on the flat eero subnet, then renumber one VLAN at a time. [Decision 010](010-rebuild-from-zero.md) replaced it with a parallel build behind the eero and a single cutover, so every host comes up on its final address from day one. The [rebuild plan](../rebuild-plan.md) has the order. Two rules from the original plan still apply:

- **Change the Sodola's management VLAN from a port that's already untagged in VLAN 10**, or you lock yourself out.
- **Keep a console or a laptop on a static `.250` address** within reach for each VLAN change.

## IPv6 later

Not part of this plan; it's a learning project for after the VLANs are stable ([ideas](../ideas.md#ipv6-dual-stack)). This plan leaves room for it: with a delegated /56 there are 256 /64s, and using the VLAN ID as the subnet ID (VLAN 50 → `…:50::/64`) keeps the same "VLAN in the address" rule.
