# 012 — Out-of-band access: Intel AMT on the MS-01, a JetKVM on the NAS

**Status:** Accepted · 2026-12-04 · reverses the `nic1` choice in [007](007-proxmox-management-on-2g5.md) · replaces the GS305 management switch from [009](009-ip-addressing-plan.md) with a GS308. Tracked in #63

## Context

Today, recovering a host that has lost its network, hung, or needs a reinstall means walking to the rack with a keyboard and monitor. The [rebuild](../rebuild-plan.md) makes that routine: every box is reinstalled from USB, and Proxmox's network, OPNsense's console install and the NAS netinst all happen at a console.

Two hosts matter. The MS-01 (`pve`) runs Proxmox and the OPNsense VM, and the XPS 8910 is the NAS. The Pis reinstall from cloud-init and the Sodola is reached from a laptop on the management switch, so neither needs a KVM.

Options weighed:

| Option | Cost | Power control | Notes |
| --- | --- | --- | --- |
| **Intel AMT on the MS-01** | ~$8 (HDMI dummy plug) | Yes | Built into the i9-13900H (vPro) and the I226-LM `nic1`. KVM, serial-over-LAN, remote ISO. Firmware patched only through Minisforum BIOS updates |
| **JetKVM per host** | ~$103 each | $19 add-on, needs a front-panel header | The MS-01 has no ATX header. Open-source app, signed updates since 0.5.x |
| **GL.iNet Comet per host** | $80–100 each | $16 add-on | PiKVM fork, 4K, Wake-on-LAN built in. Four CVEs in March 2026, fixed in 1.8.2 |
| **PiKVM V4 Mini + KVM switch** | ~$275 + ~$150 | Included | Best open-source pedigree. Pays off at 4+ hosts; the KVM switch is another failure point |
| **NanoKVM** | $69–99 | Some kits | Shipped with default root SSH, a hardcoded key and closed binaries (since fixed). Skipped on trust |

Prices from [Jeff Geerling's 2026 IP KVM roundup](https://jeffgeerling.com/blog/2026/i-tested-every-ip-kvm/) and [computingforgeeks](https://computingforgeeks.com/best-ip-kvm-homelab/), late November 2026. Check before buying.

## Decision

- **MS-01: Intel AMT on `nic1`** (I226-LM, left RJ45) at **10.20.10.40**, with an HDMI dummy plug so AMT's KVM has a display to capture. Set up by hand in the BIOS's MEBx menu (static IP, gateway 10.20.10.1, strong password, user-consent setting) and used from MeshCommander in Docker.
- **NAS: a JetKVM** on its iGPU HDMI and a USB port at **10.20.10.41**. Local password, cloud relay off, latest signed firmware. Virtual media installs the Debian netinst in Phase 4.
- **Out-of-band block .40–.49 on `mgmt`:** .40+N for the controller of host .1N. Static, since `mgmt` has no DHCP.
- **The spare Netgear GS308 replaces the GS305** as the management switch (no purchase; swapped 2026-12-04): six management ports are needed (MS-01 `nic0` and `nic1`, NAS `enp2s0`, JetKVM, Pi 4, recovery laptop), and the GS305 has four. The GS305 goes back to the spares.
- **Access:** only from admin devices, through OPNsense rules on `mgmt` (AMT TCP 16993 and 16995, the JetKVM's HTTPS UI). From outside the house, only through Tailscale (#56). No port forwards, ever.
- **NAS power control (amended 2026-12-06): a smart plug, not the JetKVM ATX board.** The NAS plugs into a smart plug on the UPS/PDU; the JetKVM's own USB adapter stays on a separate outlet. With BIOS AC Recovery = Power On, switching the plug off and on is a hard power cycle that boots the NAS again. Wake-on-LAN powers it on normally, and SSH shuts it down cleanly. (Amended 2026-12-11: Wake-on-LAN may not work from Debian: in a Debian 13 live session on 2026-12-11, `ethtool enp2s0` showed no Wake-on lines for the onboard Qualcomm Atheros QCA8171 (`alx` driver, which as far as known has no Wake-on-LAN support; unverified). Retest after the Phase 4 install. If it fails, power-on is the plug's off/on, a hard cycle from an already clean shutdown.) The plug must work locally from Home Assistant with no cloud. **Chosen 2026-12-07: Shelly Plug US Gen4** (~$25; 15 A / 1800 W, Wi-Fi, BLE, Zigbee and Matter radios, power metering; [docs](https://us.shelly.com/blogs/documentation/shelly-plug-us-gen4)), ordered 2026-12-07 on Amazon, arriving 2026-12-17 (#63). It runs on Wi-Fi with the cloud off, through HA's local Shelly integration, with its power-on default set to On. The front-panel header's pins were never identified, and the plug avoids probing Dell's non-standard header.

## Why

- **AMT is already paid for** and is the only option that gives the MS-01 remote power control. A mini PC has no ATX header for a KVM's power board.
- **Enterprise skill.** AMT provisioning, MEBx and MeshCentral are how fleets of vPro laptops and desktops are managed.
- **The JetKVM fits one box best:** small, bus-powered, 1080p60, open-source app, a clean recent security record. The GL.iNet Comet is the close runner-up.
- **One 8-port switch beats two chained GS305s,** and one is already on hand: one hop, one power brick on the UPS, one failure point instead of two, a spare port, and the GS305 stays free for the bench or the shop.

## Tradeoffs

- **AMT is a second OS with full control of the MS-01.** It runs whenever the box has standby power, and it's had critical bugs (CVE-2017-5689 accepted an empty password). Its firmware is patched only when Minisforum ships a BIOS update. This is why 007 left `nic1` unplugged. The mitigations: `mgmt` only, firewalled to admin devices, never internet-facing, a strong MEBx password, and the ME firmware version checked against Intel's advisories. To back out, unconfigure AMT in MEBx and unplug `nic1`.
- **AMT's KVM shows only the iGPU.** If the iGPU is ever passed through to a VM, the host console disappears from AMT after boot. MEBx can't tag VLANs, so `nic1` must stay on an untagged `mgmt` port.
- **AMT is TLS-only, with a self-signed certificate** (corrected 2026-12-04; this said HTTP digest on 16992). Intel removed the non-TLS ports on 13th-gen vPro ([guidance](https://www.intel.com/content/dam/support/us/en/documents/technologies/adl-non-tls-update-support-guidance.pdf)), so remote access is HTTPS on 16993 and redirection on 16995. The certificate comes from the ME's built-in CA: check its fingerprint against the one recorded in the private BIOS notes rather than trusting a browser warning blindly.
- **Not truly out-of-band from away.** OPNsense runs on the MS-01. If the MS-01 is down, the house has no internet and neither controller can be reached from outside. Inside the house they always work. Only a second WAN path (an LTE router on `mgmt`) closes that gap; it's left as an idea.
- **The JetKVM loses power with the NAS unless it has its own supply** (confirmed 2026-12-11: on the NAS's USB it shut off on a hard reset and lost its mounted ISO). It runs from its own USB adapter on the UPS through the PiKVM splitter, and stays up with the NAS off.
- **Shelly over a cheaper Matter plug.** A TP-Link Tapo P125M (~$8 each in a 3-pack) is also local through HA's Matter integration, but it has no web UI of its own, no metering, and its power-on behavior after an outage couldn't be confirmed. HA runs on the MS-01, so a recovery tool for the NAS shouldn't depend on HA being up: the Shelly's own web UI and local API can power-cycle the NAS from a browser without HA, and its metering shows a hung NAS as flat, unusual draw.
- **The smart plug can only cut power.** It has no short press for an ACPI shutdown, so a cycle is always a hard one; use it only when the NAS doesn't answer SSH. It's also one click from switching off the NAS mid-write or mid-SnapRAID sync: keep it off voice assistants and shared dashboards. It depends on AC Recovery = Power On, which a dead CMOS battery resets (the CR2032 was replaced 2026-12-06).
- **Every IP KVM is a security hole if neglected.** Keep its firmware current and its UI on `mgmt`.

## Applying it

Steps and checks live in #63. They fit the [rebuild plan](../rebuild-plan.md): buy the parts in Phase 0, swap the switch and cable in Phase 1, set up AMT with the other BIOS settings in Phase 2 (then use it for the Proxmox install), and set up the JetKVM in Phase 4.
