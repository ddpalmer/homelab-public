# Network & Homelab Plan

> Source of truth for the house network, homelab rack, and shop building.
> Consolidated on 2026-11-27 from the Gemini planning sessions
> (raw history: `history/2026-11-gemini-network-planning.md`).
> Model numbers, prices, and specs that came from Gemini are **unverified** until checked against the manufacturer.

## 1. Sites

| Site | Rack | Notes |
| ------ | ------ | ------- |
| House closet | 15U wall-mount, 19" | 7 Gbps fiber terminates here (standalone ONT) |
| Shop (detached) | 10" mini-rack (planned, "for fun") | ~200 ft from house; dusty environment, shop power has inductive loads |

## 2. Topology

> **Build order:** the network is rebuilt from zero behind the eero and cut over once ([rebuild plan](rebuild-plan.md), decision 010). The cutover and VLAN steps below describe the old migration order and stay for reference.

### Initial: OPNsense live on a dedicated NIC, flat LAN on the Sodola switch (#11, #17)

```mermaid
flowchart LR
  ONT["ISP ONT<br/>10G RJ45"] --> MC["6Com media converter"]

  subgraph MS01["MS-01 · Proxmox"]
    subgraph X710["X710-DA2 · passed through"]
      P0["ixl0 (WAN)"]
      P1["ixl1 (LAN)"]
    end
    P0 --> OPN["OPNsense VM"]
    OPN --> P1
    MGMT["nic0 · I226-V 2.5G · vmbr0<br/>Proxmox management"]
    AMT["nic1 · I226-LM · Intel AMT<br/>out-of-band"]
    GUEST["nic2 · onboard SFP+ 1 · vmbr1<br/>VMs and LXCs"]
  end

  MC -- "DAC" --> P0
  P1 -- "DAC" --> SW["Sodola SL-SWTGW2C48NS"]
  GUEST -- "DAC" --> SW
  MGMT -- "GS308 mgmt switch" --> SW
  AMT -- "GS308 mgmt switch" --> SW
  SW -- "port 4 · Cat6a" --> NAS["XPS 8910 · OMV NAS<br/>TX401"]
  SW -- "port 3 · Cat6a" --> E1["eero Max 7 #1<br/>bridge mode"]
  SW -- "port 2" --> PI["Pi 3B+ · pihole2"]
```

- OPNsense owns the X710-DA2 outright (#20, decision 005). Internet traffic never touches the Proxmox host
- Proxmox management (`vmbr0`) is on the 2.5GbE `nic0`; guests use `vmbr1` on the onboard SFP+ (decision 007). Interface map: [MS-01 interfaces](#ms-01-interfaces-pve)
- One flat untagged LAN to start. VLANs come with #12: OPNsense's `ixl1` and the guest bridge `vmbr1` then become trunks
- Only the Proxmox web UI and SSH use the 2.5G `vmbr0`. NAS ↔ Proxmox host traffic (backups to Proxmox Backup Server, NFS) runs at 10G over storage VLAN 30 (`vmbr1.30` ↔ NAS `enp3s0.30`, 10.20.30.0/24, not routed); guests reach the NAS at 10G on the LAN (decision 007)
- eero #1 needs a free RJ45 port at the cutover: port 3, once the NAS moves to its TX401 (#2), or the SM5310-T module in an SFP+ port. eero #2 needs a Cat6 run from the rack (#18); until then it stays on wireless mesh
- Out-of-band: Intel AMT on `nic1` and a JetKVM on the NAS, both on `mgmt` (decision 012, #63)
- **Fallback (no card):** OPNsense on VirtIO bridges over the onboard SFP+ ports (decision 002 design)
- **Rollback (no OPNsense):** ONT straight into eero #1, unplug OPNsense LAN from the switch, set eero to Automatic (router) mode. Steps: [eero fallback runbook](runbooks/eero-fallback.md). Config backups: [runbooks](runbooks/README.md)

### Target state

```mermaid
flowchart LR
  ONT["ISP ONT<br/>10G RJ45"] --> MC["6Com media converter<br/>RJ45 → SFP+"]
  MC -- "DAC (have)" --> WAN

  subgraph MS01["MS-01 · Proxmox"]
    WAN["X710 ixl0 (WAN, passthrough)"] --> OPN["OPNsense VM"]
    OPN --> LAN["X710 ixl1 (LAN trunk)"]
    MGMT["nic0 · 2.5G · vmbr0<br/>Proxmox management"]
    GUEST["nic2 · SFP+ · vmbr1 (VLAN-aware)<br/>VMs and LXCs"]
  end

  LAN -- "DAC" --> CORE["House core switch<br/>Sodola SL-SWTGW2C48NS"]
  GUEST -- "DAC" --> CORE
  MGMT -- "Cat6a" --> CORE
  CORE -- "10GBASE-T (Cat6)" --> NAS["XPS 8910 · Debian NAS<br/>(Ansible, decision 011)"]
  NAS -. "option · Tailscale · restic append-only (#61)" .-> REMOTE["Family member's NAS<br/>(reciprocal off-site backups)"]
  CORE -- "10GbE" --> E1["eero Max 7 #1"]
  CORE -- "10GbE" --> E2["eero Max 7 #2"]
  CORE -. "future · RJ45 4" .-> CAMSW["Camera PoE switch<br/>(house cameras)"]
  CORE -- "10G BiDi · 1 strand OS2 · ~200 ft" --> SHOP["Shop switch<br/>(10-inch rack)"]

  SHOP --> E3["eero Max 7 #3"]
  SHOP --> P["3D printers / CNC"]
  SHOP --> R["Roku / media"]
  SHOP --> SC["Shop PoE cameras"]
  SHOP -. "future" .-> BK["Shop backup server"]
```

### Key design choices

- **Router:** OPNsense as a VM on the MS-01 with a dedicated, passed-through 10Gtek X710-DA2 (`ixl0` WAN, `ixl1` LAN trunk). Proxmox management uses the 2.5GbE `nic0` (`vmbr0`); other VMs use the onboard SFP+ `nic2` (`vmbr1`). See decision 005 (supersedes the bridge design in 002) and decision 007.
- **ISP handoff:** standalone ONT → 6Com media converter → short DAC → MS-01. Keeps a hot 10GBASE-T transceiver out of the MS-01's SFP+ cage. Spare TP-Link SM5310-T 10GBASE-T SFP+ module on hand for a 5th RJ45 device on the switch.
- **Wi-Fi:** 3× eero Max 7 in bridge mode behind OPNsense, all with 10G wired backhaul where possible (two in house, one in shop on the same mesh). eero currently acts as the router until OPNsense is live.
- **Backbone:** 10G between router, NAS, eeros, and shop. Cameras and IoT on 1G/2.5G.
- **Config as code:** OPNsense, the Proxmox host, and the Pis are configured with Ansible; Proxmox VMs are defined with OpenTofu; the NAS moves from OMV to plain Debian configured by Ansible at the rebuild (decision 011). Every box installs unattended from files in [`install/`](../install/) (decision 010). Config backups are the safety net. See decision 006 (#31, #32, #33).
- **Cabling:** existing unshielded Cat6 spool + passthrough connectors for most patch cables (Cat6 is rated for 10GBASE-T to ~55 m on most NICs/switches). Exception: links through the SM5310-T SFP+ module, which is rated for Cat6a at 10G, so use factory Cat6a patches there.

### MS-01 interfaces (`pve`)

Mapped from `ls -l /sys/class/net/*/device` and `ip link` on 2026-12-02. The unattended install gives every port a fixed name by MAC (`answer.toml`). Until then the last three keep their kernel names: `enp1s0f0np0`, `enp1s0f1np1` and `wlp92s0`. Target config: [`ansible/playbooks/templates/pve/`](../ansible/playbooks/templates/pve/) (`interfaces.j2`, plus the `pveproxy` and sshd binds; decision 007). BIOS and AMT settings are kept private.

| Interface | PCI | Hardware | MAC | Role | Sodola port |
| --- | --- | --- | --- | --- | --- |
| `nic0` | 58:00.0 | I226-V 2.5GbE (right RJ45, next to USB4) | (MAC kept private) | `vmbr0`, management | 1, via the management switch (decision 009) |
| `nic1` | 5b:00.0 | I226-LM 2.5GbE (left RJ45, next to the SFP+ ports, vPro) | (MAC kept private) | Not in Linux; Intel AMT at 10.20.10.40 (decision 012) | 1, via the management switch |
| `nic2` | 03:00.0 | Onboard X710, SFP+ 1 (left, at the case edge) | (MAC kept private) | `vmbr1` guests + `vmbr1.30` storage VLAN | 7 |
| `nic3` | 03:00.1 | Onboard X710, SFP+ 2 (right) | (MAC kept private) | Spare (bond with `nic2` if used) | — |
| `x710p0` | 01:00.0 | X710-DA2, right port (**stamped P1**) | (MAC kept private) | OPNsense `ixl0` (WAN), passthrough | 8 until the cutover, then the 6Com |
| `x710p1` | 01:00.1 | X710-DA2, left port (**stamped P0**) | (MAC kept private) | OPNsense `ixl1` (LAN), passthrough | 5 |
| `wifi0` | 5c:00.0 | Onboard Wi-Fi | (MAC kept private) | Unused | — |

- **Pending change:** today `vmbr0` (host IP) is still on `nic2`, and `nic0` only has link because it was brought up by hand. Moving to the target config, steps and rollback: decision 007.
- **A port with no `auto` bridge stays admin-down.** Linux leaves an interface down until something configures it, so the switch shows no link light. `ip link set <if> up` is a quick test but doesn't survive a reboot; the interfaces file makes it permanent.
- **VFIO modules** load at boot from `/etc/modules-load.d/vfio.conf` (set by hand 2026-12-04; repo copy in [`ansible/playbooks/files/pve/`](../ansible/playbooks/files/pve/) for #33).
- **Passthrough by address, not ID.** The onboard and add-in X710s share PCI ID 8086:1572 (`lspci -nn`, 2026-12-04), so a `vfio-pci ids=` line would grab both. Pass 01:00.0 with All Functions in the VM's hardware tab instead (#20).
- **The numbers stamped on the X710-DA2 are the reverse of Linux's.** Looking at the back with the card above the onboard ports, the left port is stamped P0 but is `01:00.1`. Found 2026-12-19 by unplugging Sodola port 5 and reading `/sys/class/net/*/carrier`. FreeBSD numbers `ixl` ports in PCI function order, so 01:00.0 should be `ixl0`: confirm by MAC when OPNsense is installed.

### MS-01 drives (`pve`)

Decided 2026-12-19 (#54). Slots are numbered from the M.2/U.2 switch towards the Wi-Fi card.

| Slot | Speed | Drive | Use |
| --- | --- | --- | --- |
| 1, next to the M.2/U.2 switch | PCIe 4.0 x4 | Samsung 990 PRO 2TB | `vmpool` |
| 2, middle | PCIe 3.0 x4 | Samsung 990 PRO 2TB | `vmpool` |
| 3, next to the Wi-Fi card | PCIe 3.0 x2 | WD PC SN520 512GB | Proxmox, ISOs and images (ext4, storage `local`) |

- **`vmpool` is a ZFS mirror** (about 2 TB usable) for VM disks, set up by Ansible. One 990 PRO can fail without losing a VM, the router included. It isn't a backup.
- **Proxmox on its own drive** means a reinstall doesn't erase the VM disks. The SN520 is from 2019 and has no mirror: if it fails, reinstall on a replacement. It's an x2 drive, so the slowest slot costs it nothing.
- **The switch must be on M.2 before a drive goes in slot 1.** The board's label warns that the U.2 setting can damage an M.2 drive.
- **Checked 2026-12-19** on the old install: slot 1 (PCI `02:00.0`) links at Gen4 x4, slot 2 (`59:00.0`) at Gen3 x4, slot 3 (`5a:00.0`) at Gen3 x2. The network cards kept their PCI addresses. Each drive has a heatsink, and they clear the 140 mm fan.

## 3. Storage — XPS 8910 NAS

> Runs OpenMediaVault today. At the [rebuild](rebuild-plan.md) it becomes plain Debian 13 configured by Ansible, with the same mergerfs + SnapRAID layout (decision 011). OMV plugins below go away then.

Role: dedicated storage and backup target, physically separate from the compute host. Light services only (e.g., Pi-hole).

| Device | Connection | Role |
| -------- | ------------ | ------ |
| WD Green SN350 250GB NVMe (ordered 2026-12-07, #79) | M.2 slot | Debian OS. Replaces the Samsung 840 PRO, retired 2026-12-06 with a damaged SATA data connector. M.2 has no cables to fail and leaves the SATA ports for data |
| SanDisk SSD Plus 1TB | SATA2 | Fast SSD volume (active files, finance-app backups) |
| 3× 8TB HDD | USB-C JBOD (10 Gbps) | mergerfs pool (~24TB), SnapRAID data + content |
| 1× 8TB HDD | USB-C JBOD | SnapRAID parity |

- **No mdadm/ZFS over USB.** mergerfs + SnapRAID treats drives independently, so a USB hiccup doesn't take down an array.
- **mergerfs:** `epmfs` or `mfs` create policy, 50G minimum free space.
- **SnapRAID:** nightly diff + sync; weekly partial scrub (5–10%).
- **Plugins installed:** omv-extras, mergerfs, snapraid, writecache, backup. Planned: compose (Pi-hole), possibly nut (UPS).
- **Spinning 1TB/500GB drives** are left out (power, heat, noise). WD Red 1TB and WD Black 1TB kept as cold spares.

### Clients and shares (planned)

| Share | Protocol | Client | Location |
| ------- | ---------- | -------- | ---------- |
| `win11-backups` | SMB | 2× Windows 11 laptops (Veeam Agent Free) | mergerfs pool |
| Active docs / finance-app backups | SMB | Laptops, finance VM | 1TB SanDisk |
| `archive` | SMB | — | mergerfs pool |

- Proxmox backups need no share: Proxmox writes to Proxmox Backup Server on the NAS over storage VLAN 30, into a datastore on one 8TB data disk ([decision 013](decisions/013-proxmox-backup-server-on-nas.md), #68).
- The finance app stays hosted in the shared Windows 11 VM on Proxmox (never opened over a share). QEMU guest agent enabled so backups are filesystem-consistent; finance-app auto-backups also go to an SMB share.

## 4. Network segmentation and IP plan (decision 009)

One /24 per VLAN, `10.20.<VLAN>.0/24`, with the same ranges inside each. Design and tradeoffs: [decision 009](decisions/009-ip-addressing-plan.md). Source of truth: [`network/vlans.yaml`](../network/vlans.yaml) and [`network/hosts.yaml`](../network/hosts.yaml). VLAN work is tracked in #12.

| VLAN | Name | Subnet | Notes |
| ------ | ------ | -------- | ------- |
| 10 | `mgmt` | 10.20.10.0/24 | OPNsense, Sodola, Proxmox and NAS UI/SSH, AMT and JetKVM, Pi 4 monitoring. Untagged on Sodola port 1 (GS308 management switch) |
| 20 | `servers` | 10.20.20.0/24 | NAS data (10G), both Pi-holes. Static addresses only |
| 30 | `storage` | 10.20.30.0/24 | **Decided** (decision 007). Not routed. Proxmox host .10, NAS .11. Tagged on Sodola ports 4 and 7 |
| 40 | `cameras` | 10.20.40.0/24 | No internet; trunked over shop fiber; NVR on Proxmox or OMV |
| 50 | `lan` | 10.20.50.0/24 | eeros and all Wi-Fi (eero can't tag), laptops, printer, Home Assistant (primary NIC) |
| 60 | `iot` | 10.20.60.0/24 | Wired IoT, Home Assistant (second NIC) |
| 70 | `shop` | 10.20.70.0/24 | 3D printers, CNC: can be reached from `lan`, can't reach it |
| 80 | `lab` | 10.20.80.0/24 | Kubernetes (#19) |

Inside each /24: `.1` OPNsense, `.2`–`.9` network gear, `.10`–`.29` physical hosts (same last octet in every VLAN), `.30`–`.99` VMs and fixed devices, `.100`–`.199` DHCP, `.200`–`.249` virtual IPs, `.250`–`.254` temporary. Today's flat 10.20.4.0/22 stays through the OPNsense cutover and is retired after the VLAN migration.

Home Assistant has a NIC on both `lan` and `iot` (.30 on each), so it discovers Wi-Fi devices on `lan` without an mDNS repeater ([decision 015](decisions/015-home-assistant-on-lan-and-iot.md)).

DNS: OPNsense DHCP hands out the Pi-holes. Upstream is Quad9 for now, moving to a local Unbound recursive resolver (#21). A secondary Pi-hole on the Raspberry Pi 3B+ keeps DNS up during NAS or MS-01 reboots (#10).

## 5. Hardware & shopping list

### Phase 1 — bring the NAS online at 10G (today's order)

| Item | Status | Notes |
| ------ | -------- | ------- |
| 10G NIC for XPS 8910 | **Chosen: RJ45 (10GBASE-T)** | **TP-Link TX401** (Marvell/Aquantia: v1.0 = AQC107, v2.0 = AQC113; in-kernel `atlantic` driver, no vendor driver needed), multi-gig 1/2.5/5/10G, includes a 1.5 m Cat6a cable. Alternative: Intel X550-T1 (`ixgbe`). Avoid the older, hotter X540. Installed in the x4 slot (2026-11-30), keeping x16 free. Plugs into Sodola port 4. #1 |
| Cat6a patch cables | **Ordered:** 5× Cable Matters 3 ft shielded (+1.5 m in the TX401 box) | NAS and eero #1 to the switch, spares for later. #1 |

### Core switch (#17; bought early on a Cyber Monday deal, see decision 004)

| Item | Status | Notes |
| ------ | -------- | ------- |
| House core switch | **Ordered: Sodola SL-SWTGW2C48NS** ($186.99) | Port map below |
| SFP+ DAC cables | **Arrived:** 4× 10Gtek 2 m passive (2026-12-02) | All four in use, see the port map |

#### Sodola port map

Installed and patched 2026-12-02. Ports 1–4 are RJ45 (10GBASE-T), 5–12 are SFP+ (numbering as cabled; check it matches the front-panel labels). The eero is still the router, so this is the pre-cutover layout. The GS305 management switch went in on 2026-12-03 (decision 009).

| Port | Type | Today (2026-12-03) | Cable | After the cutover (#11) |
| --- | --- | --- | --- | --- |
| 1 | RJ45 | Netgear GS308 management switch uplink ([port map](#management-switch-port-map)): MS-01 `nic0`, NAS onboard 1GbE | — | Same, `mgmt` VLAN 10 untagged (decision 009) |
| 2 | RJ45 | Pi 3B+ `pihole2` | Generic Cat5 (fine: the Pi tops out near 300 Mbps) | Same, `servers` VLAN 20 untagged |
| 3 | RJ45 | Free (the NAS onboard 1GbE moved to the GS305 on 2026-12-03) | — | eero #1, on one of its 10G ports, `lan` VLAN 50 untagged |
| 4 | RJ45 | NAS TX401 (`enp3s0`), link up but not configured | Generic Cat6a | Same. VLAN 1 untagged + storage VLAN 30 tagged; `servers` VLAN 20 untagged after #12 |
| 5 | SFP+ | MS-01 X710-DA2 port `01:00.1` (left port, stamped P0) | 10Gtek DAC | OPNsense LAN `ixl1` |
| 6 | SFP+ | 6Com media converter → eero #1 LAN port (eero WAN port → ONT) | 10Gtek DAC | Free: the 6Com moves to the X710 WAN port → shop BiDi later (#15) |
| 7 | SFP+ | MS-01 onboard SFP+ 1 (`nic2`), `vmbr0` today, `vmbr1` guests after decision 007 | 10Gtek DAC | Same. VLAN 1 untagged + storage VLAN 30 tagged |
| 8 | SFP+ | MS-01 X710-DA2 port `01:00.0` (right port, stamped P1) | 10Gtek DAC | Free: this DAC is replaced by the 6Com's link to `ixl0` |
| 9–12 | SFP+ | Spare | — | SM5310-T for another RJ45 device, camera PoE switch uplink |

- Ports 5 and 8 show link only once the X710 ports are up (on the host for testing, or in OPNsense after passthrough). Port 5 is on the LAN port (`01:00.1`), so that cable doesn't move at the cutover. Checked 2026-12-19, when `pve` went back in the rack.
- **RJ45 budget (decision 009):** an unmanaged Netgear on port 1 is the management switch (MS-01 `nic0` and AMT, NAS onboard 1GbE and JetKVM, Pi 4; a GS308 since 2026-12-04, decision 012), which frees port 3 for eero #1. Everything on it is a management interface, so an unmanaged switch is fine there. This replaces decision 008's access switch on port 2. eero #2's house run (#18) still needs another port: the SM5310-T in an SFP+ port (10G over Cat6a ≤30 m).

#### Sodola management

From the switch's System Information page, 2026-12-03. The admin password is in a password manager, not in this repo.

| Setting | Value |
| --- | --- |
| Model | SL-SWTGW2C48NS (managed) |
| Management IP | 10.20.10.2/24, set 2026-12-03 (factory 10.20.2.1). Still on untagged VLAN 1 until #12 ([decision 009](decisions/009-ip-addressing-plan.md#applying-it)) |
| System name / location | Sodola 10G Switch / Main Rack |
| Firmware | 1.1.1.34, built Feb 21 2025. Matches the newest file on [Sodola's firmware page](https://www.sodola-network.com/pages/firmware-updated-for-sodola-managed-switch) (`HRRF_F11134_SL-SWTGW2C48NS_0221_en`, checked 2026-12-03) |
| Services | HTTP on (no HTTPS shown), SNMP off |
| Clock | Wrong (2025-01-02, UTC+8). Set the time zone and NTP once the switch can reach 10.20.10.1 (#12) |

- **Reaching it before #12:** the eero LAN (10.20.4.0/22) has no route to 10.20.10.0/24, so plug a laptop into management switch port 4 with a static 10.20.10.250/24. Everything is still untagged VLAN 1, so any port works.
- **HTTP only** sends the admin password in clear text, one more reason to keep the UI on `mgmt`.
- Sodola's notes for upgrades: don't skip versions, back up the config first, and don't power off during the ~5 minute flash.
- **Config backup:** Management > Configuration > Save Configuration first (copies running to startup on the switch), then Management > Configuration > Manual Upgrade with Action **Backup**, Method **HTTP**, Configuration **Running Configuration**; the browser downloads the file. The same page can push to a TFTP server, but only when clicked: there's no SSH, CLI, API or scheduled backup, so export by hand after each change.

#### Management switch port map

Netgear GS308 (unmanaged, 8× 1GbE), swapped in from the spares 2026-12-04 to make room for the out-of-band controllers ([decision 012](decisions/012-out-of-band-access.md), #63). It replaced the GS305 that went in on 2026-12-03 ([decision 009](decisions/009-ip-addressing-plan.md)); ports 1–4 kept their devices. Everything on it is a management interface: it sits behind Sodola port 1, which becomes `mgmt` VLAN 10 untagged with #12. Until then it's on the flat LAN. Power it from the UPS.

| Port | Device | After #12 |
| --- | --- | --- |
| 1 | MS-01 `nic0` (I226-V, `vmbr0`), links at 1G | 10.20.10.10 |
| 2 | NAS onboard 1GbE (`enp2s0`, holds 10.20.4.32 today) | 10.20.10.11 |
| 3 | JetKVM on the NAS (since 2026-12-08; 10.20.4.39 from the eero for now) | 10.20.10.41 |
| 4 | Free | Recovery laptop (static 10.20.10.250) |
| 5 | MS-01 `nic1` (I226-LM), Intel AMT (cabled 2026-12-19) | 10.20.10.40 |
| 6 | Free | Pi 4 monitoring (#16), 10.20.10.13 |
| 7 | Free | Free |
| 8 | Uplink to Sodola port 1 | Same |

- Only one uplink. An unmanaged switch doesn't run STP, so a second cable to the Sodola makes a loop.

**House core switch requirements** (updated 2026-11-27)

- 1U, 19" rackmount
- ≥3 SFP+ (MS-01 LAN, shop BiDi fiber, + NAS if SFP+)
- Native 10GbE RJ45 for 2× eero (no transceivers)
- ~~PoE for house cameras~~: **not required.** Cameras come later and may bring their own PoE switch, which can uplink to the core.
- Gigabit house drops can come from a cheap access switch later

**Not chosen (upgrade path): MikroTik CRS312-4C+8XG-RM** (verified on mikrotik.com; ~$699 list, ~$720 at Newegg)

- 8× 1/2.5/5/10G RJ45 + 4× 10G combo (RJ45 *or* SFP+), dual PSU, 1U, RouterOS or SwOS
- Combo ports: MS-01 (DAC), shop BiDi, **2 spare** (room for OPNsense NIC passthrough later). RJ45: NAS, eero ×2, camera PoE switch uplink, access switch uplink, 3 spare
- Tradeoffs: has fans (fine in a closet); only 12 ports total; RouterOS has a learning curve (useful as a skill)

**Chosen: Sodola SL-SWTGW2C48NS** (~$229 list, bought at $186.99; reviewed by ServeTheHome)

- 1U, 4× 10GBASE-T + 8× SFP+, basic web management (VLANs, QoS, STP, LLDP), has a fan (not silent)
- Ports: RJ45 = NAS, eero ×2, 1 spare. SFP+ = MS-01 (DAC), shop BiDi, 6 spare (extra RJ45 via SM5310-T-type modules)
- Tradeoffs vs CRS312: ~1/3 the price and more SFP+, but only 4 RJ45, a less capable management UI, and an uncertain firmware/security update track record. Change the default admin/admin and keep management on a trusted VLAN
- Make sure the listing is the *managed* model; Sodola also sells unmanaged variants

**Earlier candidates** (from Gemini; verify specs):

- UniFi Pro XG 10 PoE — 10× 10GbE PoE + **only 2 SFP+**; needs UniFi controller (can run in an LXC)
- TP-Link TL-SX3206HPP — 4× 10GbE PoE++ + **only 2 SFP+**
- MikroTik CRS309-1G-8S+IN (8× SFP+) + separate 24-port PoE access switch — two-box option
- Earlier, pre-PoE/10GbE-RJ45 candidates: Aruba Instant On 1930 24G 4SFP+, TP-Link SG3428X, MikroTik CRS328-24P-4S+RM

### Phase 2 — eero 10G backhaul + house cameras

- Move both house eeros behind OPNsense in bridge mode on 10GbE ports
- House PoE cameras

### Phase 3 — shop link

| Item | Notes |
| ------ | ------- |
| Fiber | **Have:** 2× Corning D3D301EB49R100F (100 ft each, pre-terminated Pushlok, **single strand**, OS2, outdoor dielectric drop) + Corning coupler → ~200 ft |
| Optics | **Matched pair** of 10G BiDi SFP+ (e.g., 1270/1330 nm upstream in house + 1330/1270 nm downstream in shop) |
| Adapters (each end) | Pushlok→SC/APC shroud (Corning KT-PL-SHROUD-SC, verify) + SC/APC→LC/UPC simplex OS2 patch cord |
| Conduit | ≥1"–1¼" Sch 40 PVC, wide sweeps, pull string; coupler in an accessible handhole or indoors, never buried |
| Shop switch | 10" rack, ≥2 SFP+ (fiber + future backup server), 8× 2.5G PoE+. Candidates: ROBOfiber RB10-802S-PSE, Linovision 8-port 2.5G PoE, VIMIN 8-port (unmanaged — no VLANs, avoid) |
| Shop UPS | Pure sine wave; switch, eero, printers |
| Dust protection | Filtered/enclosed cabinet for switch + future server |

### Other

- Replacement PSU for the XPS 8910 (original is ~10 years old): standard ATX, ≤140 mm deep. **Installed 2026-12-06:** Corsair RM750e (140 mm, fully modular, fan off at low load) from the local Best Buy; alternatives considered in #14. No slimline adapter needed since the optical drive was removed.
- **Ordered 2026-12-07:** WD Green SN350 250GB NVMe ($79.97) as the NAS OS drive, replacing the 840 PRO (#79). Chosen over an OEM Samsung PM9C1b ($66.99) for WD's 3-year warranty and a better-rated seller; flash prices were well above the ~$20–30 first estimated.
- UPS for the house rack + `openmediavault-nut`.
- Out-of-band access (#63, decision 012): JetKVM for the NAS (~$103, arrived 2026-12-07), HDMI dummy plugs for the MS-01 (a UGREEN 4-pack, ~$9, arrived 2026-12-07), the PiKVM USB power/data splitter and a 5V USB adapter to power the JetKVM independently of the NAS (bought 2026-12-06: an Insignia 20W USB-C charger and a 6 ft USB-C cable). A Shelly Plug US Gen4 (~$25) for the NAS's power, controlled locally from Home Assistant (ordered 2026-12-07, arriving 2026-12-17). The GS308 management switch comes from the spares.

## 6. Current status (as of 2026-12-06)

- [x] XPS 8910: GPU removed, 4× 8GB Crucial DDR4 (32GB) — fixed POST error by reseating
- [x] OMV installed on Samsung 840 PRO (UEFI, Secure Boot disabled)
- [x] omv-extras + mergerfs, snapraid, writecache, backup plugins installed
- [x] SnapRAID array + drives configured
- [x] Ordered TX401 NAS NIC + Cat6a patches (#1), Sodola switch + 2× DACs (decision 004), X710-DA2 for OPNsense (decision 005)
- [x] Sodola switch racked and patched (2026-12-02, #17); see the port map in §5
- [x] X710-DA2 accepted (2026-12-05, #20): burn-in passed and passthrough verified in a test VM; keeping it
- [x] Replaced the NAS PSU with a Corsair RM750e and the CMOS battery (2026-12-06, #14)
- [ ] NAS offline since 2026-12-04, waiting for its rebuild (Phase 4). Then the [rebuild plan](rebuild-plan.md) takes over: NAS on its TX401 (#2), Proxmox management on `nic0` (decision 007), OPNsense cutover (#11)

Remaining work is tracked as GitHub issues, labeled `phase-0` to `phase-7` by the [rebuild plan](rebuild-plan.md)'s phases. The pinned Build map issue lists what's ready to work on, what's blocked and on what, with a dependency chart; it's rebuilt automatically, so this page doesn't repeat it.

## 7. Future projects

### UPS monitoring and graceful shutdown (NUT) — #13

**Goal:** on a power outage, shut down the house rack cleanly in order before the Tripp Lite battery runs out.

- **NUT server:** the NAS, with the UPS USB cable plugged in (`nut-server` with the `usbhid-ups` driver, deployed by Ansible after the rebuild; decision 011)
- **NUT clients:** Proxmox on the MS-01 (`upsmon` in client mode); optionally the Pis
- **Shutdown order:** Proxmox VMs → MS-01 host → NAS last (so no vzdump is writing mid-shutdown). The NAS also powers down the USB JBOD cleanly
- **Trigger:** low-battery or a fixed on-battery timer (e.g., 10 min), whichever comes first. Leave enough runtime for the slowest host
- **Power-on:** BIOS "AC Recovery = Power On" on the NAS (and the MS-01 equivalent) so everything returns after power is restored
- **Alerts:** email/notification on on-battery, low-battery, and power restored
- **Test:** do a controlled pull of wall power during a maintenance window, and record the measured load and runtime here
- **Notes:** OPNsense runs on the MS-01, so the internet goes down when the MS-01 shuts down. Notifications must go out before that. Model: Tripp Lite SMART1500LCD, USB only (runtime specs in the private inventory).

### Redundant DNS: secondary Pi-hole on the Pi 3B+ (#10)

**Goal:** DNS stays up when the NAS (primary Pi-hole) or the MS-01 (OPNsense) is down.

- **Primary:** Pi-hole in Docker on the NAS with host networking, at 10.20.20.11 ([decision 014](decisions/014-pihole-host-networking.md), #9)
- **Secondary:** Raspberry Pi 3B+ (1GB) on a SupTronics X862 shield with the WD Blue 500GB moved back from the NAS. It boots from SSD (no SD-card wear) and is independent of both the NAS and the MS-01. The 3B+'s ~300 Mbps NIC is irrelevant for DNS
- **Config sync:** blocklists and local DNS records replicated from primary to secondary (e.g., nebula-sync)
- **Clients:** OPNsense DHCP hands out both IPs. Clients use whichever answers, so both must carry the same config
- **Caveat:** if OPNsense itself is down there's no internet anyway, but local name resolution and DHCP leases already handed out keep working
- **Pi 5** is kept free for bigger projects

### Monitoring and alerting on the Pi 4 (#16)

**Goal:** know when something breaks, from a box that doesn't share a failure with the things it watches.

- **Host:** Raspberry Pi 4 (8GB, M.2 SSD), separate from the NAS and the MS-01
- **Stage 1:** Uptime Kuma for up/down checks on OPNsense, Proxmox, the NAS, both Pi-holes, the switch, the eeros, and internet reachability, plus notifications
- **Stage 2:** Prometheus + Grafana. node_exporter on hosts, SNMP for the switch/OPNsense, plus Pi-hole, SMART/SnapRAID, and UPS metrics, with alert rules
- **Caveat:** phone alerts need the internet, which depends on OPNsense. Keep a local view (dashboard) for when the router itself is down

### Kubernetes learning cluster (#19)

**Goal:** hands-on Kubernetes, packaging, and GitOps, built entirely as code in this repo.

- **Where:** VMs on the MS-01 (128GB RAM). Start with 1 control plane + 2 workers, then grow to 3 + 3 to practice HA. Talos Linux (an immutable, API-managed OS built for Kubernetes) rather than k3s on a general distro, since Talos teaches the declarative model end to end
- **Provisioning:** OpenTofu/Terraform ([`terraform/`](../terraform/)) creates the VMs and Talos configs
- **Stack:** Cilium (CNI + LB IPs), Gateway API ingress, cert-manager, external-dns → Pi-hole, Helm + Kustomize, Argo CD watching `k8s/` in this repo, SOPS + age for secrets, NFS CSI to OMV, kube-prometheus-stack into the #16 Grafana. Once the base cluster is stable: Istio service mesh in ambient mode (mTLS between services, traffic policy, and mesh telemetry into Grafana). Ambient mode runs alongside Cilium as the CNI but needs specific Cilium settings (verify against the Istio docs)
- **Tools:** kubectl, k9s, kubectx/kubens, talosctl, helm, argocd CLI, istioctl
- **Network:** lab VLAN once #12 exists
- **Stretch:** Raspberry Pi 5 as an arm64 worker
- **CPU placement:** the i9-13900H is a hybrid CPU (6 P-cores + 8 E-cores). Consider pinning OPNsense to P-cores (Proxmox VM CPU affinity) and letting cluster workers use the rest, so routing isn't starved during heavy cluster work

### Dotfiles repo (#50)

**Goal:** rebuild any workstation or admin shell from git: same aliases, tools, and settings everywhere, with no secrets in the repo.

- **Where:** a separate dotfiles repo (private to start). It follows you across machines, so it doesn't belong in this repo
- **Manager:** decide between chezmoi (per-machine templates, built-in age encryption that matches the sops + age plan in #31), GNU Stow (plain symlinks, simplest), or a bare git repo. chezmoi is the likely pick because the targets differ
- **Targets:** `alienware` WSL (Ubuntu 26.04, the Ansible/OpenTofu control node, #31), the Argon ONE UP (arm64), a future control VM on Proxmox, and a minimal profile for the Pis and servers
- **Contents:** `~/.bash_aliases` (git, Ansible, OpenTofu, kubectl, Docker shortcuts), `~/.bashrc`/`~/.profile` additions, `~/.gitconfig`, `~/.ssh/config` (no keys), and a bootstrap that installs the toolchain (OpenTofu from its apt repo, Ansible + ansible-lint via pipx, kubectl, jq, yq). WSL-only pieces (`explorer`/`open`, VS Code on PATH, `/etc/wsl.conf` with `appendWindowsPath = false`) only apply on WSL
- **Never committed:** SSH and age private keys, kubeconfigs, tokens. A secret scan runs in CI
- **CI:** shellcheck + shfmt and markdownlint on PRs, with the same branch → PR → squash workflow as this repo
- **Done when:** a fresh WSL distro (or the Argon ONE UP) is fully set up from the dotfiles README alone

## 8. Notes & corrections to the Gemini plan

1. **SFP+ port budget vs. switch choice.** Both 10GbE-PoE switches Gemini ended on have only 2 SFP+ cages, but you need 3 (MS-01, shop fiber, NAS). Resolved: the NAS uses a 10GBASE-T NIC and the core switch is the Sodola SL-SWTGW2C48NS (8× SFP+, 4× 10GBASE-T). (#1)
2. **eero and VLANs: confirmed limitation.** eero supports one VLAN tag on the ISP/WAN side only, with no per-SSID VLANs on the internal network. Every Wi-Fi client lands on one untagged segment. To isolate devices: wire them into VLAN access ports, use OPNsense rules per device/IP, or add a VLAN-capable AP for an IoT SSID later. (#12)
3. **OPNsense as a VM is a single point of failure.** Rebooting the MS-01 or Proxmox takes the internet down. Fine for a homelab, but plan for maintenance windows, keep a config backup, and keep the eero setup documented as a fallback. (#11)
4. **Where do Proxmox backups go?** Gemini first said the mergerfs pool, then the 1TB SanDisk. Rotating vzdump files are a poor fit for SnapRAID, which is designed for mostly-static data: files that change between syncs reduce what parity can recover. The SanDisk has no redundancy. Resolved: Proxmox Backup Server on the NAS, whose immutable chunks suit SnapRAID ([decision 013](decisions/013-proxmox-backup-server-on-nas.md), #5)
5. **BiDi optics must be a matched U/D pair.** Gemini suggested mixing an FS.com module with a StarTech module. Buy a matched pair from one vendor so the wavelengths line up. (#15)
6. **PCIe slot facts were inconsistent.** Gemini said both "the x4 slot has a closed back" and "an x8 card fits the x4 slot." Resolved: the TX401 went into the x4 slot, leaving x16 free.
7. **Docker on the NAS.** Gemini first said skip Compose and later said Pi-hole is fine. Current plan: a few light services only, with Docker data on an SSD (not the OS disk). Pi-hole uses host networking; plain Debian leaves port 53 free ([decision 014](decisions/014-pihole-host-networking.md), #9).
8. **Hardening:** tracked in #6.
