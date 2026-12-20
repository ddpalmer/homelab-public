# Ideas (undecided)

Possible projects that aren't committed yet. An idea becomes a GitHub issue once it's decided on.
Hardware details are kept in a private copy of this repo.

## CI/CD and DevOps learning projects

The [rebuild plan](rebuild-plan.md#phase-7-platform-and-services-no-household-downtime) (Phase 7) sets which of these come first: #2–5 move up, while #6 (Semaphore/AWX), #7 (GitLab CI) and #8 (Forgejo) are demoted. Each one builds on the config-as-code setup in [decision 006](decisions/006-config-as-code-tooling.md). The order is a suggestion: earlier items are cheap and pay off right away, later ones need the earlier ones in place. The baseline lint workflow (markdownlint, `ansible-lint`, `yamllint`, `tofu validate`) is already planned in #31.

| # | Project | What it teaches | Fits the lab because |
| --- | --- | --- | --- |
| 1 | **pre-commit hooks** | The `pre-commit` framework runs the same linters locally before each commit | Catches lint errors before CI does; works in WSL |
| 2 | **Renovate** | Automated dependency PRs, grouping, auto-merge rules | Decision 006 pins OpenTofu, providers, and Ansible collections, and `oxlorg.opnsense` must track OPNsense versions. Renovate opens a PR per bump |
| 3 | **Security scanning in CI** | gitleaks (secrets), Trivy or Checkov (IaC misconfig), tflint | A safety net for the "secrets never in git" rule and the sops files |
| 4 | **`tofu plan` on PRs, apply on merge** | A self-hosted GitHub Actions runner in an LXC on Proxmox, ephemeral runners, OIDC to AWS for the state bucket (no long-lived keys), GitHub Environments with required approval before apply | The real GitOps loop for VMs (#33). The repo is private, which makes a self-hosted runner reasonable. Give the runner a token scoped to Proxmox VMs only, never router credentials at first |
| 5 | **Packer VM templates** | Image pipelines with the `proxmox-iso` builder and cloud-init | OpenTofu then clones a known-good template instead of installing from ISO. Pairs with #4 |
| 6 | **Ansible runs from a UI on a schedule** | Semaphore UI (light) or AWX (heavier, runs on Kubernetes) | Runs the weekly OPNsense drift check from #32 without the laptop |
| 7 | **GitLab CI comparison** | `.gitlab-ci.yml`, GitLab runners, pipelines vs workflows | Mirror this repo to gitlab.com (free) and port the lint workflow. Self-hosting GitLab needs ~4–8 GB RAM; the MS-01 can spare it |
| 8 | **Forgejo + Forgejo Actions** | Self-hosted git forge with GitHub Actions-compatible workflows | A fully in-house alternative to #7: most GitHub workflows run with small changes, and it's light enough for the NAS or a small VM |
| 9 | **GitOps on Kubernetes** | Argo CD (or Flux) reconciling `k8s/` | Already planned in #19; try Flux there as a comparison |
| 10 | **Logs next to metrics** | Loki + Alloy shipping logs into the Grafana from #16 | OPNsense, Proxmox, and Pi-hole logs in one place; add to #16 when stage 2 is done |

Skipped for now: Backstage and other platform-engineering portals, and Crossplane. They solve team-scale problems a single-person lab doesn't have. A service mesh (Istio) was moved into the cluster plan (#19) on 2026-12-02, for mTLS between services and as part of the cluster-security work.

## More VMs and containers for `pve`

Common homelab VMs, checked against this repo on 2026-12-19. Beyond the three household VMs (OPNsense, Home Assistant, Win11), the cluster VMs are already planned: Talos (#19), kubeadm (#48), and the self-hosted runner LXC plus Packer templates (#58).

**Common picks already placed elsewhere:**

- NAS on bare-metal Debian, not a TrueNAS VM ([decision 011](decisions/011-nas-on-debian-with-ansible.md)); Proxmox Backup Server on the NAS ([decision 013](decisions/013-proxmox-backup-server-on-nas.md))
- Pi-hole on NAS Compose and the Pi 3B+ ([decision 014](decisions/014-pihole-host-networking.md)); Uptime Kuma and Grafana on the Pi 4, then the cluster (#16)
- Tailscale (#56), Caddy or Traefik (#57), SSO and secrets in the cluster (#59), HomeBox on NAS Compose (#88)
- Mosquitto and Zigbee2MQTT run as Home Assistant OS add-ons, so they need no VM of their own
- Vaultwarden: skipped, the existing password manager covers it

### Candidates

| # | Idea | Form | Why it fits | Tradeoff |
| --- | --- | --- | --- | --- |
| 1 | **RHEL or Rocky Linux Ansible targets** | VMs, created and destroyed by OpenTofu | Good Ansible practice, including STIG hardening. The free Red Hat Developer subscription covers personal RHEL use (verify current terms) | Short-lived by design; don't leave them running |
| 2 | **Staging OPNsense** | VM with VirtIO NICs on an isolated bridge | Test #32 playbooks before they touch the real router, and give CI (#58) a safe target | A second OPNsense to keep on the same version as production |
| 3 | **Nested Proxmox, 2–3 nodes** | VMs with nested virtualization | Practice clustering, quorum, HA, Ceph and major upgrades without risking the host everything runs on | RAM-hungry; nested guests run slower. Build it, learn, destroy it |
| 4 | **Ops node with Semaphore** | LXC | Runs Ansible on a schedule, such as the weekly OPNsense drift check, without the laptop (CI/CD #6 above) | One more box holding credentials: scope its tokens like the runner's |
| 5 | **Kali or throwaway Linux desktop** | VM | DevSecOps practice, and testing VLAN isolation from inside each VLAN | Keep it off `mgmt`; snapshot and roll back instead of patching |
| 6 | **Household apps: Immich, Paperless-ngx, Jellyfin, Frigate** | NAS Compose (Immich, Paperless); LXC with the iGPU (Jellyfin, Frigate) | Immich gives family photos a home (see the [storage sizing](#storage-sizing-rough-to-firm-up)). The rebuild plan keeps the MS-01's iGPU free for Quick Sync and OpenVINO | Household services raise the bar for uptime and backups; Frigate waits for cameras |

### Where each one runs

- **Household services that must not break** go on NAS Compose, following the HomeBox decision in #88.
- **Learning workloads that get rebuilt** go on the cluster or in throwaway VMs.
- **Anything with its own OS or kernel** (Windows, FreeBSD, Talos, HAOS, nested Proxmox) has to be a VM.
- **A small Linux service that needs host hardware**, like the iGPU, fits an LXC. Passing a device into an unprivileged LXC is fiddly, and LXCs can't live-migrate.

**RAM isn't the limit yet; CPU and heat are closer.** The three household VMs use 20 GiB, a 3+3 Talos cluster about 24–32 GB (#19) and a three-node kubeadm cluster 12 GiB (#48). That's roughly 56–64 of the 128 GB, before Proxmox's own use, so a few of these fit alongside. The 20 CPU threads are shared with the router, and the MS-01 already throttles at 90 °C under all-core load (#74). Make the learning VMs easy to destroy with OpenTofu, and run them one project at a time.

## SmartiPi touchscreen kits

Hardware: SmartiPi Touch 2 and SmartiPi Touch Pro, each with an official RPi 7" touchscreen and RPi camera module. Flex cables on hand for both Pi 3/4 and Pi 5.

### Possible uses

- **Monitoring wall display.** A kiosk browser showing Uptime Kuma / Grafana from the Pi 4 (#16), mounted near the rack or desk. Needs very little compute.
- **Shop 3D-printer monitor.** A touchscreen at the printers with the camera aimed at the bed, for watching long prints (OctoPrint, or the printer's own camera stream).
- **Home Assistant panel.** A wall-mounted touchscreen dashboard for the existing Home Assistant VM.

**Which Pi?**

| Option | Tradeoff |
| -------- | ---------- |
| Pi 3B+ in the Touch Pro | The Touch Pro has room for the X862 SSD shield (with a flexible USB cable). But the 3B+ is planned as the secondary Pi-hole (#10). A Pi-hole could share a box with a light kiosk, but a display crash or update would then affect DNS |
| Pi 4 out of its Argon case | Loses the Argon M.2 base, so storage moves to a USB SSD or SD card. Conflicts with monitoring (#16) unless the display *is* the monitoring box |
| Pi 5 out of its Argon case | Most capable, but reserved for a bigger project |
| Buy another Pi (Pi 4 or 2GB Pi 5) | Cheapest way to avoid reshuffling existing roles |

**Combined option worth considering:** the Pi 4 does monitoring *and* drives a SmartiPi display showing its own dashboards, so one box covers both #16 and the wall display. Cost: loses the Argon M.2 base.

## Spare GTX 1080 Ti (11GB)

- Local LLMs (Ollama / llama.cpp) and CUDA learning
- GPU object detection for a camera NVR (e.g., Frigate), if still supported for Pascal when cameras arrive
- Needs a full-size host with a suitable PSU. Doesn't fit the MS-01, and would undo the low-power NAS

## MS-01 PCIe slot (now holds the X710-DA2)

Slot facts: physically x16, electrically PCIe 4.0 x8, **low-profile single-slot only**, no auxiliary power (slot power only, ~75W max). **No bifurcation**, so multi-M.2 cards need an onboard PCIe switch. Card compatibility varies (some cards fail to boot), and tall brackets/retention can interfere with the SFP+ cage. (Sources: ServeTheHome MS-01 review, Minisforum statements via VirtualizationHowTo.)

| Option | Why | Tradeoff |
| -------- | ----- | ---------- |
| Low-profile GPU (RTX A2000 12GB / RTX 2000 Ada 16GB) | Local LLMs and CUDA on Proxmox via passthrough. Fills the 1080 Ti idea without a new host | $$ (used A2000 ~$300+); 70W of heat in a small box |
| Low-profile Intel Arc A310 | Cheap AV1/transcode and OpenVINO | The MS-01's iGPU already does Quick Sync and OpenVINO (e.g., Frigate), so this adds little |
| Dual SFP+ NIC passed through to OPNsense (e.g., Intel X710-DA2) | Router fully isolated from the Proxmox host; good PCIe-passthrough/IOMMU practice | Uses 1–2 more switch SFP+ ports (the Sodola has 6 spare, so not a constraint) |
| NVMe carrier with a PCIe switch (e.g., QNAP QM2) | More fast VM storage, or Ceph later | Needs a switch chip (no bifurcation); more heat |

**Current leaning:** leave it empty until a need appears. If local AI becomes a goal, a low-profile RTX card here beats building a host for the 1080 Ti.

### Deep dive: giving OPNsense dedicated NICs

Three ways to connect OPNsense on the MS-01 (the onboard SFP+ pair is an Intel X710):

| | A. VirtIO bridges (current plan) | B. Pass through onboard X710 | C. Add an X710-DA2 card, pass it through |
| --- | --- | --- | --- |
| OPNsense WAN/LAN | `vmbr1`/`vmbr0` on onboard SFP+ | Onboard SFP+ 0/1 owned by the VM | Card ports A/B owned by the VM |
| Proxmox host + other VMs | Share onboard SFP+ 1 (10G) | Onboard 2.5GbE (×2, optionally LACP) | Onboard SFP+ (10G) |
| Router/host isolation | WAN touches a host bridge (no IP) | Full | Full |
| Multi-gig routing | VirtIO on FreeBSD can bottleneck at multi-gig (verify with testing) | Native `ixl` driver + offloads | Native `ixl` driver + offloads |
| Cost | $0 | $0 | ~$60–120 used, low-profile bracket |
| Sodola SFP+ ports used (of 8) | MS-01, shop: **6 spare** | OPNsense LAN, shop: **6 spare** (host on 2.5G, needs an RJ45 port or SFP+ RJ45 module) | OPNsense LAN, Proxmox, shop: **5 spare** |

Notes:

- Passthrough ties the VM to the hardware. Fine for one node, but no live migration, and IOMMU grouping must allow it.
- X710 cards can be picky about non-Intel-coded optics/DACs. Check compatibility.
- **The Sodola switch has SFP+ ports to spare for all three.** Option B's 2.5G host link needs an RJ45 port (only 1 spare) or an SFP+ RJ45 module.

**Adopted 2026-11-29: option C** (10Gtek X710-DA2, decision 005, #20).

~~**Suggested path:** start with A, benchmark routed throughput (iperf3 across OPNsense plus real WAN speed tests). If it falls well short of 7 Gbps, try B (free). Buy C only if B's 2.5G host link becomes the bottleneck.~~

## External drive rack + HBA for the NAS

The XPS 8910's x16 slot is free since the TX401 went into the x4 slot. An HBA there plus an external drive rack (bought or 3D printed) would grow the mergerfs + SnapRAID pool beyond the 4-bay USB JBOD, without being limited by the case's drive bays.

| Part | Notes |
| --- | --- |
| HBA | LSI SAS2308/SAS3008-based card (e.g., 9207-8e, 9300-8e) flashed to **IT mode**, so each disk passes straight to Linux. External ports (`-8e`) give a clean cable exit; one card drives 8 disks. Runs hot: needs a fan on the heatsink in a desktop case |
| Cheaper alternative | ASM1166 6-port SATA card: cool and cheap, but internal SATA ports only. Avoid port-multiplier (JMB5xx) cards |
| Cabling | External SAS cable to a SAS-to-4×SATA fan-out at the rack. Keep the SATA leg short (~1 m) |
| Power | Separate PSU for the rack. 3.5" drives pull ~2 A at 12 V during spin-up (unverified rule of thumb; check drive datasheets), so ~16 A on 12 V for 8 drives. A used ATX PSU works |
| Power sequencing | Rack must be up whenever the NAS is: an add2psu-style relay switches the rack PSU on with the NAS PSU. Disks vanishing under OMV look like failed drives to SnapRAID and mergerfs |
| Grounding and UPS | Both PSUs on the same UPS/PDU, so the data cables don't bridge two grounds. Count the rack's load in the UPS runtime budget (#13) |

**Why over more USB:** an HBA removes the USB bridge as a single point of failure for every disk. **Why not yet:** the 4× 8TB pool isn't full, and the NAS PSU replacement (#14) comes first.

## Custom rack mounts for the small devices

**Goal:** give every small box in the house rack a fixed, labeled spot, instead of loose on the two Tec Mojo shelves. Space isn't the problem: the rack has 8U free. The gains are cables that stay put (a bumped USB-C cable silently takes the JetKVM down), labels that match the port maps, and better airflow. Vendors with custom 1U/2U mounts for devices that aren't rack-native: [Rackify](https://rackify.net) and [3D Rack Mounts](https://3drackmounts.com). Prices and fit unverified; mounts are often ~$30–80 each.

| Device | Mount notes |
| --- | --- |
| MS-01 (`pve`) | The most useful one: it throttles at 90 °C (#74). Pick a mount that keeps the front intake and rear exhaust clear, or adds a fan. Minisforum may sell its own (unverified) |
| ISP ONT | Keep it at the top of the rack, and keep the fiber's bend radius and some slack. ISP-owned, so it can be swapped for a different model: prefer a mount it lifts out of without tools |
| GS308 management switch | 1U, or share a 1U panel with other small boxes. Easy |
| JetKVM | Can move into the rack with longer HDMI and USB cables to the NAS (on hand). Keep the PiKVM splitter and its USB adapter on the same mount |
| Pi 4, Pi 3B+ | Wait until the cases are final: the 3B+ gets an X862 SSD shield (#10) and the Pi 4 has an M.2 SSD, so a mount for a bare board may not fit |
| 6Com media converter | Moves at the cutover (#11); mount it after |
| NAS (tower) | Stays on the floor for now. Racking a tower means a deep vented shelf with the tower on its side (~4U, unverified), plus the USB JBOD; revisit with the [drive rack + HBA](#external-drive-rack--hba-for-the-nas) idea |

**Why not yet:** custom mounts fit one exact device, and the set is still changing (the cutover, the X862 shield). Re-racking unplugs nearly everything, so it shouldn't come before the cutover. **Until then:** the shelves plus Velcro or adhesive cable anchors and labels cover most of the bump risk. **When:** after the cutover (Phase 7), sketch a U layout, buy the set at once, and re-rack in one maintenance window. The MS-01 mount can come sooner if it helps #74.

## Reciprocal off-site backups with a family member

**Goal:** a NAS at my house and one at a family member's house in another city, each holding the other's off-site backups. Replaces the S3 leg of the rebuild's Phase 7h for bulk data ([rebuild plan](rebuild-plan.md#phase-7-platform-and-services-no-household-downtime)). Fits after Phase 7a, once Proxmox Backup Server and Tailscale exist.

- **Link:** Tailscale on each NAS, with ACLs that let each NAS reach only the other's backup port. No port forwards, and both ends can be behind NAT. WireGuard between the two routers is the hands-on alternative but ties the link to both routers. Headscale can replace the hosted control plane later
- **Backups:** restic (or Kopia) pushing to a `rest-server` on the other NAS in **append-only** mode, so ransomware on one side can't delete its own history. The receiving side prunes on a schedule with a separate credential. Data is encrypted before it leaves, so neither side can read the other's files
- **VM backups:** a Proxmox Backup Server at each end can pull-sync from the other, keeping deduplication and verification
- **Bandwidth:** the other end is symmetric 1 Gbps fiber (to confirm). At that speed a terabyte moves in about 3 hours, so seed over the link unless the first copy is well past 10 TB. Schedule transfers overnight and set a quota per side
- **Alerting:** a late backup must alert (Uptime Kuma push checks or Healthchecks); silent failure is the usual way off-site backups die
- **The other end** depends on how hands-on the other household wants to be: an appliance they run themselves (Synology, or TrueNAS on UGREEN hardware), a Debian box I manage remotely with the same Ansible, or a shared learning project. Their hardware, storage needs and interest level decide it.

### Storage sizing (rough, to firm up)

| Use | Rough size |
| --- | --- |
| Laptop images (Veeam, 2 laptops) | About 1.5× each laptop's used space: 0.5–1 TB |
| Proxmox VM backups (PBS, about 30 days) | 0.3–0.6 TB with deduplication |
| Documents and the finance app | Under 50 GB (SSD) |
| Family photos and videos | Unknown: often 0.5–2 TB. Immich would give them a home on the NAS |
| Cluster volumes, metrics and logs | 0.2–0.5 TB |
| The other site's copy, hosted here | Unknown |
| Media, later | 4–20+ TB |

Without media, about 3–5 TB of the 24 TB pool. Keep the pool under about 80% full. SnapRAID parity must be at least as large as the largest data disk, so bigger drives mean upgrading parity first.

## Remote access from outside the house (Tailscale vs. WireGuard)

**Goal:** reach the homelab (OMV, Proxmox, Home Assistant, SSH, Pi-hole as DNS) from a phone or laptop away from home, **without exposing any service's web UI or SSH to the internet**.

| Option | How it works | Tradeoff |
| --- | --- | --- |
| Tailscale | WireGuard underneath, plus a hosted coordination service that handles keys and NAT traversal. A **subnet router** (one node, e.g., a Pi or an LXC) exposes the LAN without installing Tailscale on every device. MagicDNS and ACLs built in | No inbound port forward, works behind CGNAT. Free personal plan (verify current limits). Depends on a third-party control plane; Headscale is the self-hosted replacement |
| Plain WireGuard on OPNsense | WireGuard is built into OPNsense. Clients connect to a UDP port forwarded on the WAN | Full control, nothing third party, and teaches keys, routing, and firewall rules end to end. Needs a reachable public IP (check the ISP isn't CGNAT) and dynamic DNS if the IP changes. Lives on the router, so it's down whenever the MS-01 is |
| Both | WireGuard on OPNsense as the main path; Tailscale on a Pi as a backup path that doesn't depend on OPNsense | Two things to maintain |

**Leaning:** Tailscale subnet router first (quick win, no WAN changes), then WireGuard on OPNsense after the cutover (#11) as the learning project. Either way, point remote clients' DNS at the Pi-holes.

## IPv6 dual stack

**Goal:** run IPv6 alongside IPv4 on every VLAN, as a learning project. Start once the OPNsense cutover (#11) and the VLANs (#12) are stable, as its own phase.

- **Prefix delegation:** OPNsense requests a prefix from the ISP with DHCPv6-PD on the WAN (check what size the ISP hands out; a /56 gives 256 /64s, a /60 only 16). Each VLAN gets a /64, with the VLAN ID as the subnet ID (VLAN 50 → `…:50::/64`) to match the IPv4 plan ([decision 009](decisions/009-ip-addressing-plan.md))
- **SLAAC vs DHCPv6:** router advertisements, why Android doesn't do DHCPv6, privacy addresses, and how that changes "reservations"
- **Firewalling without NAT:** every device gets a globally routable address, so the inbound default-deny rules are the only protection. Good practice for the ICMPv6 types you must allow
- **Dual-stack DNS:** Pi-hole on both stacks, ULA (`fd00::/8`) or stable addresses for the DNS servers, so a prefix change from the ISP doesn't break DNS
- **Gotchas:** a changing delegated prefix renumbers every VLAN; the eeros in bridge mode pass IPv6 through (verify); the storage VLAN stays IPv4-only
- **Skills:** IPv6-only and dual-stack Kubernetes and cloud VPCs are increasingly common

## GPS time server (stratum 1)

**Goal:** show the network a good time. A GPS-disciplined clock on a Pi gives the house its own stratum-1 source that keeps working when the WAN is down. Logs, TLS certificates, Kerberos and monitoring all depend on correct clocks.

**Baseline first** (in #32, not this idea): OPNsense serves NTP on each VLAN's `.1` from public servers, NTS-authenticated where possible (`time.cloudflare.com`; NTS needs the `os-chrony` plugin, **verify**). DHCP hands out `.1`, and a firewall redirect catches clients with hardcoded NTP servers.

| Option | Hardware | Accuracy | Notes |
| --- | --- | --- | --- |
| **NTP with PPS** | The spare Pi 5, Adafruit Ultimate GPS HAT, active antenna | Microseconds | Cheap. gpsd + chrony with the PPS pin. Plenty for anything in the house |
| **NTP and PTP grandmaster** | Pi 5, TimeHAT V4 (u-blox ZED-F9T plus an Intel i226 NIC for hardware timestamps), active antenna | Tens of nanoseconds (author's tests) | [Jeff Geerling's Time Pi](https://github.com/geerlingguy/time-pi), with an Ansible playbook for gpsd, chrony and ptp4l. Costs several times more (check prices). No device here needs PTP; it's the learning project |

- **Where it fits:** OPNsense uses the Pi as its preferred source, with public servers as fallback. Clients keep pointing at `.1`, so nothing changes for them. The Pi sits on `mgmt` with a static address from `hosts.yaml`
- **Antenna is the real constraint:** GPS needs a sky view. Test a window-mounted active antenna near the rack for a lock first; otherwise plan a roof or exterior mount, with a grounded surge protector on the coax
- **The Pi 5 is in an Argon ONE case with a PCIe NVMe base.** A GPS HAT needs the GPIO header, and the TimeHAT also needs the PCIe connector the NVMe uses, so this likely means a different case and booting from SD or USB (**verify**)
- **Config as code:** Raspberry Pi OS with cloud-init, then Ansible (Jeff's playbook as the starting point), like the other Pis
- **PTP extras (if the TimeHAT):** the MS-01's X710 and I226-LM support hardware timestamping (**verify**), so `pve` could be a PTP client. Monitor offset and jitter in Grafana (#16)

## Outdoor Wi-Fi coverage (eero Outdoor 7)

**Why:** AT&T cell signal is weak on the property, but Wi-Fi calling works well, so outdoor Wi-Fi gives phone coverage outside too (yard, driveway, between house and shop).

**Hardware (eero docs):** Wi-Fi 7 dual-band (2.4/5 GHz, no 6 GHz), IP66, one 2.5GbE port powered by **PoE+ (802.3at) or better** (standard PoE isn't enough), up to 15,000 sq ft unobstructed. Joins the existing eero mesh. Two units can form a point-to-point wireless bridge with line of sight (not needed here, since we have fiber). ~$350, or ~$400 bundled with the outdoor PoE+ adapter.

### Options

- **Shop exterior** (most likely): wired to the shop switch, which is already planned to have PoE+ (#15). Covers the yard between buildings
- **House exterior:** the Sodola core switch has no PoE, so it needs a PoE+ injector, or the eero outdoor adapter and an outdoor outlet
- **Wireless only:** the eero outdoor PoE+ adapter plugged into an outdoor outlet, meshing wirelessly (no cable run, lower throughput)

**Before buying:** finish the shop link and the indoor shop eero first, then walk the property with a phone (Wi-Fi signal and a Wi-Fi call) to find real gaps. The shop eero may cover more than expected, or the metal building may block it.

**If installing:** use outdoor-rated, UV-resistant Cat5e/Cat6 (eero recommends round cable), add a drip loop, and put a grounded surge protector on any outdoor copper run. Exterior PoE cameras will need the same kind of runs, so plan them together.

## VirtualizationHowTo picks (not yet adopted)

- **Pocket ID:** lightweight OIDC provider with passkey logins, giving single sign-on across the lab (Grafana, Argo CD, Proxmox, etc.). Pairs well with #19
- **Warpgate:** bastion host for SSH/web access into the lab
- **Changerawr:** a changelog for lab changes that aren't in code

Adopted: keepalived VIP for the Pi-hole pair (in #10), and VLAN isolation testing (in #12).

## Microcontroller projects (Picos, Pico W, Zero 2 W)

- **Shop environment sensors:** Pico W with temperature/humidity (and maybe dust or VOC) sensors in the shop and the 3D-printer area, reporting to Home Assistant
- **Rack monitoring:** a wired Pico with temperature sensors in the 15U rack and near the MS-01 and the NAS, feeding the monitoring stack (#16)
- **Pi Zero 2 W:** a small always-on helper, such as a third DNS node, a Wi-Fi coverage probe for the outdoor-coverage test, or a print-monitor camera
