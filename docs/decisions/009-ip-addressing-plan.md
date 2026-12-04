# 009 — IP addressing plan: a /24 per VLAN, fixed ranges, and a management switch

**Status:** Accepted · 2026-12-03 · supersedes [008](008-netgear-access-switch-for-1g.md) (Netgear placement) · amends [007](007-proxmox-management-on-2g5.md) (storage VLAN addresses, `nic0` link speed) · seeds #12 · the migration order in Applying it is replaced by the parallel build in [010](010-rebuild-from-zero.md)

## Context

The fixed IPs in `network/hosts.yaml` weren't planned. They are whatever the eero handed out in its default 10.20.4.0/22, later claimed as reservations. The OPNsense cutover (#11) and the VLAN plan (#12) are the moment to replace them with a scheme you can read at a glance.

The NAS also has two ports (onboard 1GbE `enp2s0`, TX401 10G `enp3s0`). Decision 008 put the 1G port on an unmanaged Netgear with the Pi 3B+, on the servers VLAN, which forces both NAS ports into one subnet (bond or leave one unaddressed). The goal here is the same split as the Proxmox host: management (OMV UI, SSH) on 1G, data and storage on 10G. No managed RJ45 switch is coming soon, so the split has to work with the unmanaged GS305s on hand.

## Decision

### Subnets: `10.20.<VLAN>.0/24`

The VLAN ID is the third octet, so an address tells you its VLAN. Source of truth: `network/vlans.yaml`.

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

VLAN 1 (the switch default) carries nothing once the migration is done. During the migration it holds today's flat 10.20.4.0/22.

**Why 10.20.x and not 10.x or 172.16.x:**

- **10.0.0.0/8 collides with work.** Corporate VPNs often route all of 10/8, and Kubernetes defaults live there too (Talos pods 10.244.0.0/16, services 10.96.0.0/12). Staying out of 10/8 avoids overlaps when you're on a work VPN at home or running the cluster.
- **172.16.0.0/12 collides with Docker.** Docker's default bridge is 172.17.0.0/16 and new Compose networks take 172.18+.
- **Not 10.20.0.x or 1.x.** Those are what hotels, coffee shops and other people's routers use. Remote access (Tailscale or WireGuard, see [ideas](../ideas.md#remote-access-from-outside-the-house-tailscale-vs-wireguard)) breaks when the far side uses the same subnet. VLAN IDs 10–80 stay clear of those.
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

| Host | `mgmt` (10) | `servers` (20) | `storage` (30) | `lan` (50) | `iot` (60) | Today (eero) |
| --- | --- | --- | --- | --- | --- | --- |
| OPNsense | .1 | .1 | — | .1 | .1 | eero is .4.1 |
| Sodola switch | .2 | | | | | 10.20.2.1 (factory) |
| eero #1 "Basement" | | | | .5 | | .4.1 (router mode) |
| eero #2 "Hallway" | | | | .6 | | .4.24 |
| eero #3 (shop) | | | | .7 | | — |
| `mycroft` (MS-01) | .10 | | .10 | | | .4.30 |
| `openmediavault` (NAS) | .11 | .11 | .11 | | | .4.32 |
| `pihole2` (Pi 3B+) | | .12 | | | | .4.36 |
| Pi 4 monitoring (#16) | .13 | | | | | — |
| `homeassistant` (VM 102) | | | | | .30 | .4.45 |
| `Win11` (VM 101) | | | | .30 | | — |
| Canon TS3722 | | | | .40 | | .4.21 |

OPNsense also takes `.1` on `cameras`, `shop` and `lab`. The primary Pi-hole either shares the NAS's 10.20.20.11 (host networking) or takes 10.20.20.30 (macvlan); #9 decides. Clients then get DNS from 10.20.20.11 (or .30) and 10.20.20.12.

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
| `enp2s0` | 1G, via GS305 | 10.20.10.11/24 | No | OMV web UI, SSH |
| `enp3s0` | 10G, Sodola port 4 | 10.20.20.11/24 | **Yes**, 10.20.20.1 | SMB/NFS for clients, Pi-hole, updates |
| `enp3s0.30` | 10G, tagged | 10.20.30.11/24 | No | Proxmox storage and vzdump |

The OMV UI and SSH listen only on 10.20.10.11, the same pattern as the Proxmox binds in decision 007 (verify how OMV 8 restricts nginx and SSH to one address).

**Why this, not a bond or a managed switch:**

- **It's the real split, with no purchase.** Management lands in its own VLAN, behind OPNsense, which is what you asked for.
- **It removes 008's accepted risk.** The Pi-hole no longer shares L2 with NAS management. It sits on `servers`, where the NAS's data address is anyway.
- **Every device on the GS305 is a management interface.** An unmanaged switch is fine where everything plugged into it belongs to one VLAN. That's the rule from the [inventory](../inventory.md#spare-switches).
- **Same port count as 008.** Port 3 still frees up for eero #1.

**Tradeoffs:**

- **The Proxmox management link drops from 2.5G to 1G.** Since PR #41, NAS traffic uses storage VLAN 30 at 10G, so `vmbr0` only carries the UI, SSH, updates and ISO uploads. An 8 GB ISO upload takes about 70 s instead of 30 s. Decision 007's reason for `nic0` becomes "a separate port", not "2.5G".
- **The GS305 is a single point of failure for management.** If it dies, the UIs and SSH on both hosts are unreachable, but data, storage, DNS and routing keep working. Recovery is the console, or moving a cable to a Sodola port. Put it on the UPS.
- **The multi-homed routing trap.** The NAS answers routed clients (SMB from `lan`), so its default gateway has to be on `servers`. Admin traffic from `lan` to 10.20.10.11 would then arrive on `enp2s0` and leave on `enp3s0`. OPNsense sees half a conversation and drops it. **Fix: outbound NAT on OPNsense's `mgmt` interface** for admin traffic, so the NAS sees it coming from 10.20.10.1 and answers on the same port. This is OPNsense config (code), not OMV config. The alternative, source-based policy routing on the NAS, lives outside OMV's GUI and fights decision 006.
- **Rule of thumb for multi-homed hosts:** talk to a box on the address in your own subnet if it has one. The Pi 4 (on `mgmt`) checks the NAS at 10.20.10.11, and Proxmox mounts storage at 10.20.30.11. Hitting 10.20.20.11 from `mgmt` takes an asymmetric path for the same reason.
- **Laptops reach management only through OPNsense.** Wi-Fi is all on `lan`, so allow `lan` → `mgmt` UI/SSH from your laptop's reservation only, or later from the VPN.

**Options not taken:**

- **Bond (008 as written).** One IP on `servers` for UI, SSH and data, with the 1G port as an active-backup failover. Simplest, and no routing trap, but no management split, and the storage VLAN breaks during a failover (the GS305 path is access-only). Pick this if the NAT rule is more moving parts than you want.
- **Managed GS305E/GS308E-class switch.** A real 802.1Q trunk to a small switch would allow both VLANs on it. Ruled out: no managed RJ45 switch is coming soon.

### Sodola management address

Final: **10.20.10.2/24**, gateway 10.20.10.1, management VLAN 10. Until VLANs exist it needs an address on today's flat LAN. Steps in [Applying it](#applying-it).

## Config as code

- `network/vlans.yaml`: VLANs, subnets, gateways, DHCP pools (#12).
- `network/hosts.yaml`: one entry per host, with an address per VLAN, the MAC per interface, and `static` or `reservation`.
- Ansible (#32) reads both and writes OPNsense's VLAN interfaces, DHCP ranges and reservations, and Unbound host overrides. OPNsense 25.x has deprecated ISC DHCP for Dnsmasq or Kea ([OPNsense docs](https://docs.opnsense.org/manual/isc.html)); pick in #11.
- The Proxmox interfaces file, `pveproxy` and sshd binds take their addresses from `hosts.yaml` once Ansible templates them (#33).
- The Sodola and OMV stay GUI-managed; their settings are recorded in these files and in config backups.

## Applying it

Order matters: **cut over first, renumber second.** The OPNsense cutover keeps the flat 10.20.4.0/22 (OPNsense takes 10.20.4.1), so the eero rollback stays valid. Then move one VLAN at a time and retire 10.20.4.0/22 last.

1. **Now: give the Sodola a real address on the flat LAN** (#17). **Done 2026-12-03, but straight to the final 10.20.10.2/24** instead of the interim 10.20.7.2/22 below. That skips a renumber at #12, but the switch UI is unreachable from the eero LAN and Wi-Fi until OPNsense routes `mgmt`: reach it from a laptop set to 10.20.10.250/24 on GS305 port 4. Details in [network-plan.md](../network-plan.md#sodola-management). The factory default 10.20.2.1 (with `admin`/`admin`, from the manual, unverified) isn't reachable from the eero LAN.
   1. Plug a laptop into a free Sodola port (9–12 needs a copper SFP; or unplug the Pi from port 2 for a few minutes). Set the laptop to 10.20.2.250/24, no gateway.
   2. Browse to <http://10.20.2.1>, log in, and **change the password first**.
   3. Set the management IP to **10.20.7.2/22**, gateway 10.20.4.1, DNS 10.20.4.1. The eero hands out low addresses (10.20.4.21–.45 today), so the top of the /22 is free; check the eero client list first. Save, then also save to startup config if the UI separates them (unverified for Sodola).
   4. Put the laptop back on DHCP and browse to <http://10.20.7.2>. Note the firmware version (#17).
2. **Storage VLAN 30** goes in with the new numbers right away (10.20.30.10 host, 10.20.30.11 NAS), since nothing uses it yet.
3. **GS305 management switch** (done 2026-12-03, [port map](../network-plan.md#gs305-management-switch-port-map)): move the MS-01 `nic0` cable from Sodola port 1 to the GS305, uplink the GS305 to port 1, and plug in the NAS `enp2s0`. Still all flat LAN, so nothing renumbers yet. Check `ethtool nic0` shows 1000Mb/s.
4. **OPNsense cutover** (#11) on 10.20.4.0/22.
5. **VLANs** (#12), one at a time, each with a console or laptop fallback:
   1. `mgmt` 10: OPNsense interface, then the Sodola (**change its management VLAN while plugged into a port that's untagged in VLAN 10**, or you lock yourself out), then Proxmox `vmbr0` and its binds, then the NAS `enp2s0`, then the outbound NAT rule.
   2. `servers` 20: NAS `enp3s0` (moves its gateway here), then `pihole2`. Update DHCP's DNS servers in the same change.
   3. `lan` 50: eero ports, then the pool. Clients renew into it.
   4. `iot`, `shop`, `cameras`, `lab` as devices arrive.
6. Retire 10.20.4.0/22 when the DHCP leases page shows nothing left on it.

## IPv6 later

Not part of this plan; it's a learning project for after the VLANs are stable ([ideas](../ideas.md#ipv6-dual-stack)). This plan leaves room for it: with a delegated /56 there are 256 /64s, and using the VLAN ID as the subnet ID (VLAN 50 → `…:50::/64`) keeps the same "VLAN in the address" rule.
