# Network & Homelab Plan

> Source of truth for the house network, homelab rack, and shop building.
> Consolidated on 2026-11-27 from earlier planning sessions.
> Model numbers, prices, and specs that came from Gemini are **unverified** until checked against the manufacturer.

## 1. Sites

| Site | Rack | Notes |
| ------ | ------ | ------- |
| House closet | 15U wall-mount, 19" | 7 Gbps fiber terminates here (standalone ONT) |
| Shop (detached) | 10" mini-rack (planned, "for fun") | ~200 ft from house; dusty environment, shop power has inductive loads |

## 2. Topology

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
    HOST["Onboard SFP+ 0 · vmbr0<br/>Proxmox host + other VMs"]
  end

  MC -- "DAC" --> P0
  P1 -- "DAC" --> SW["Sodola SL-SWTGW2C48NS"]
  HOST -- "DAC" --> SW
  SW -- "RJ45 1 · Cat6a" --> NAS["XPS 8910 · OMV NAS<br/>TX401"]
  SW -- "RJ45 2 · Cat6a" --> E1["eero Max 7 #1<br/>bridge mode"]
  SW -- "RJ45 3 · house run" --> E2["eero Max 7 #2<br/>bridge mode"]
```

- OPNsense owns the X710-DA2 outright (#20, decision 005). Internet traffic never touches the Proxmox host
- One flat untagged LAN to start. VLANs come with #12: OPNsense's `ixl1` and the host's `vmbr0` then become trunks
- NAS ↔ Proxmox backups run at 10G through the switch (host link on onboard SFP+ 0)
- eero #2 needs a Cat6 run from the rack (#18); until then it stays on wireless mesh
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
    HOST["Onboard SFP+ 0 · vmbr0 (VLAN-aware)<br/>Proxmox host + VMs"]
  end

  LAN -- "DAC" --> CORE["House core switch<br/>Sodola SL-SWTGW2C48NS"]
  HOST -- "DAC" --> CORE
  CORE -- "10GBASE-T (Cat6)" --> NAS["XPS 8910 · OMV NAS"]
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

- **Router:** OPNsense as a VM on the MS-01 with a dedicated, passed-through 10Gtek X710-DA2 (`ixl0` WAN, `ixl1` LAN trunk). Proxmox host and other VMs use the onboard SFP+ 0 via `vmbr0`. See decision 005 (supersedes the bridge design in 002).
- **ISP handoff:** standalone ONT → 6Com media converter → short DAC → MS-01. Keeps a hot 10GBASE-T transceiver out of the MS-01's SFP+ cage. Spare TP-Link SM5310-T 10GBASE-T SFP+ module on hand for a 5th RJ45 device on the switch.
- **Wi-Fi:** 3× eero Max 7 in bridge mode behind OPNsense, all with 10G wired backhaul where possible (two in house, one in shop on the same mesh). eero currently acts as the router until OPNsense is live.
- **Backbone:** 10G between router, NAS, eeros, and shop. Cameras and IoT on 1G/2.5G.
- **Config as code:** OPNsense, the Proxmox host, and the Pis are configured with Ansible; Proxmox VMs are defined with OpenTofu; OMV stays GUI-managed. Config backups are the safety net. See decision 006 (#31, #32, #33).
- **Cabling:** existing unshielded Cat6 spool + passthrough connectors for most patch cables (Cat6 is rated for 10GBASE-T to ~55 m on most NICs/switches). Exception: links through the SM5310-T SFP+ module, which is rated for Cat6a at 10G, so use factory Cat6a patches there.

## 3. Storage — XPS 8910 running OpenMediaVault

Role: dedicated storage and backup target, physically separate from the compute host. Light services only (e.g., Pi-hole).

| Device | Connection | Role |
| -------- | ------------ | ------ |
| Samsung 840 PRO 128GB | SATA1 | OMV OS (installed) |
| ~~WD Blue M.2 SATA 500GB~~ | M.2 slot | Moving to the Pi 3B+ as the secondary Pi-hole's drive (#10) |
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
| `proxmox-backups` | NFS (restricted to MS-01 IP) | Proxmox vzdump | **TBD — #5** |
| `win11-backups` | SMB | 2× Windows 11 laptops (Veeam Agent Free) | mergerfs pool |
| Active docs / finance-app backups | SMB | Laptops, finance VM | 1TB SanDisk |
| `archive` | SMB | — | mergerfs pool |

- The desktop finance app stays hosted in the shared Windows 11 VM on Proxmox (never opened over a share). QEMU guest agent enabled so backups are filesystem-consistent; Finance-app auto-backups also go to an SMB share.

## 4. Network segmentation (proposed — not yet decided)

| VLAN | Purpose | Notes |
| ------ | --------- | ------- |
| 1 / untagged | Trusted LAN + management | MS-01 mgmt, NAS, switch mgmt. NAS lives here so backup traffic doesn't cross the firewall |
| ? | IoT / Home Assistant | |
| ? | Shop equipment | 3D printers, CNC — can be reached from LAN, can't reach LAN |
| 40 | Cameras / NVR | No internet; trunked over shop fiber; NVR on Proxmox or OMV |
| ? | Lab | |

DNS: OPNsense DHCP hands out the Pi-holes. Upstream is Quad9 for now, moving to a local Unbound recursive resolver (#21). A secondary Pi-hole on the Raspberry Pi 3B+ keeps DNS up during NAS or MS-01 reboots (#10).

## 5. Hardware & shopping list

### Phase 1 — bring the NAS online at 10G (today's order)

| Item | Status | Notes |
| ------ | -------- | ------- |
| 10G NIC for XPS 8910 | **Chosen: RJ45 (10GBASE-T)** | **TP-Link TX401** (Marvell/Aquantia: v1.0 = AQC107, v2.0 = AQC113; in-kernel `atlantic` driver, no vendor driver needed), multi-gig 1/2.5/5/10G, includes a 1.5 m Cat6a cable. Alternative: Intel X550-T1 (`ixgbe`). Avoid the older, hotter X540. Installed in the x4 slot (2026-11-30), keeping x16 free. Plugs into Sodola RJ45 1. #1 |
| Cat6a patch cables | **Ordered:** 5× Cable Matters 3 ft shielded (+1.5 m in the TX401 box) | NAS and eero #1 to the switch, spares for later. #1 |

### Core switch (#17; bought early on a Cyber Monday deal, see decision 004)

| Item | Status | Notes |
| ------ | -------- | ------- |
| House core switch | **Ordered: Sodola SL-SWTGW2C48NS** ($186.99) | Port map below |
| SFP+ DAC cables | **Ordered:** 2× 10Gtek 2 m passive | X710 `ixl1` → switch, MS-01 onboard SFP+ 0 → switch (the existing short DAC goes 6Com → X710 `ixl0`) |

#### Sodola port map

| Port | Device |
| ------ | -------- |
| RJ45 1 | NAS (TX401) |
| RJ45 2 | eero #1 |
| RJ45 3 | eero #2 (needs a house Cat6 run) |
| RJ45 4 | Spare → camera PoE switch uplink later |
| SFP+ 1 | OPNsense LAN: X710 `ixl1` (DAC) |
| SFP+ 2 | Shop BiDi fiber (#15) |
| SFP+ 3 | Proxmox host + VMs: MS-01 onboard SFP+ 0 (DAC) |
| SFP+ 4–8 | Spare (SM5310-T for a 5th RJ45 device) |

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

- Replacement PSU for the XPS 8910 (original is ~10 years old): standard ATX, ≤140 mm deep. Candidates: Seasonic Focus 450W Gold, SilverStone Strider Gold S 550W. No slimline adapter needed since the optical drive was removed.
- UPS for the house rack + `openmediavault-nut`.

## 6. Current status (as of 2026-11-30)

- [x] XPS 8910: GPU removed, 4× 8GB Crucial DDR4 (32GB) — fixed POST error by reseating
- [x] OMV installed on Samsung 840 PRO (UEFI, Secure Boot disabled)
- [x] omv-extras + mergerfs, snapraid, writecache, backup plugins installed
- [x] SnapRAID array + drives configured
- [x] Ordered TX401 NAS NIC + Cat6a patches (#1), Sodola switch + 2× DACs (decision 004), X710-DA2 for OPNsense (decision 005)
- [ ] Hardware arriving Mon 2026-11-30: NAS NIC (#2), X710 (#20, test within the return window), switch (#17), then OPNsense cutover (#11)

Remaining work is tracked as GitHub issues, grouped by milestone:

| Phase | Issues |
| ------- | -------- |
| 1: NAS online at 10G | ~~#1 order NIC + Cat6a~~ · #2 install 10G NIC · #3 writecache · #4 shares + Proxmox storage · #5 backup target decision · #6 OMV hardening · #7 SnapRAID schedule + SMART · #8 Veeam on laptops |
| 2: Router and services | #17 install switch · #20 install + test X710 · #18 eero #2 cable run · #9 Compose + Pi-hole · #10 secondary Pi-hole on Pi 3B+ · #16 monitoring on Pi 4 · #11 OPNsense cutover · #12 VLAN plan · #13 NUT · #14 replace NAS PSU |
| 3: Shop | #15 shop fiber link |

## 7. Future projects

### UPS monitoring and graceful shutdown (NUT) — #13

**Goal:** on a power outage, shut down the house rack cleanly in order before the Tripp Lite battery runs out.

- **NUT server:** OMV NAS, with the UPS USB cable plugged in (`openmediavault-nut` plugin, `usbhid-ups` driver)
- **NUT clients:** Proxmox on the MS-01 (`upsmon` in client mode); optionally the Pis
- **Shutdown order:** Proxmox VMs → MS-01 host → NAS last (so no vzdump is writing mid-shutdown). The NAS also powers down the USB JBOD cleanly
- **Trigger:** low-battery or a fixed on-battery timer (e.g., 10 min), whichever comes first. Leave enough runtime for the slowest host
- **Power-on:** BIOS "AC Recovery = Power On" on the NAS (and the MS-01 equivalent) so everything returns after power is restored
- **Alerts:** email/notification on on-battery, low-battery, and power restored
- **Test:** do a controlled pull of wall power during a maintenance window, and record the measured load and runtime here
- **Notes:** OPNsense runs on the MS-01, so the internet goes down when the MS-01 shuts down. Notifications must go out before that. Confirm the exact UPS model on the label first.

### Redundant DNS: secondary Pi-hole on the Pi 3B+ (#10)

**Goal:** DNS stays up when the NAS (primary Pi-hole) or the MS-01 (OPNsense) is down.

- **Primary:** Pi-hole in Docker on the OMV NAS (#9)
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
- **Provisioning:** OpenTofu/Terraform (`terraform/`) creates the VMs and Talos configs
- **Stack:** Cilium (CNI + LB IPs), Gateway API ingress, cert-manager, external-dns → Pi-hole, Helm + Kustomize, Argo CD watching `k8s/` in this repo, SOPS + age for secrets, NFS CSI to OMV, kube-prometheus-stack into the #16 Grafana
- **Tools:** kubectl, k9s, kubectx/kubens, talosctl, helm, argocd CLI
- **Network:** lab VLAN once #12 exists
- **Stretch:** Raspberry Pi 5 as an arm64 worker
- **CPU placement:** the i9-13900H is a hybrid CPU (6 P-cores + 8 E-cores). Consider pinning OPNsense to P-cores (Proxmox VM CPU affinity) and letting cluster workers use the rest, so routing isn't starved during heavy cluster work

## 8. Notes & corrections to the Gemini plan

1. **SFP+ port budget vs. switch choice.** Both 10GbE-PoE switches Gemini ended on have only 2 SFP+ cages, but you need 3 (MS-01, shop fiber, NAS). Resolved: the NAS uses a 10GBASE-T NIC and the core switch is the Sodola SL-SWTGW2C48NS (8× SFP+, 4× 10GBASE-T). (#1)
2. **eero and VLANs: confirmed limitation.** eero supports one VLAN tag on the ISP/WAN side only, with no per-SSID VLANs on the internal network. Every Wi-Fi client lands on one untagged segment. To isolate devices: wire them into VLAN access ports, use OPNsense rules per device/IP, or add a VLAN-capable AP for an IoT SSID later. (#12)
3. **OPNsense as a VM is a single point of failure.** Rebooting the MS-01 or Proxmox takes the internet down. Fine for a homelab, but plan for maintenance windows, keep a config backup, and keep the eero setup documented as a fallback. (#11)
4. **Where do Proxmox backups go?** Gemini first said the mergerfs pool, then the 1TB SanDisk. Rotating vzdump files are a poor fit for SnapRAID, which is designed for mostly-static data: files that change between syncs reduce what parity can recover. The SanDisk has no redundancy. Consider a dedicated non-SnapRAID disk/folder, or Proxmox Backup Server. (#5)
5. **BiDi optics must be a matched U/D pair.** Gemini suggested mixing an FS.com module with a StarTech module. Buy a matched pair from one vendor so the wavelengths line up. (#15)
6. **PCIe slot facts were inconsistent.** Gemini said both "the x4 slot has a closed back" and "an x8 card fits the x4 slot." Resolved: the TX401 went into the x4 slot, leaving x16 free.
7. **Docker on the NAS.** Gemini first said skip Compose and later said Pi-hole is fine. Current plan: a few light services only, with Docker data on an SSD (not the OS disk). Pi-hole on the host needs port 53 free. (#9)
8. **Hardening:** tracked in #6.
