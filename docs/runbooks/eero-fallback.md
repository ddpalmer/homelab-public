# eero fallback (bypass OPNsense)

**Goal:** get the house back on the internet using eero #1 as the router, without OPNsense or the MS-01.

**Use when:** OPNsense is down and a quick fix (reboot the VM, [restore a config](opnsense-backup-restore.md)) didn't work or isn't worth the wait.

**Time:** about 10 minutes, plus up to a few minutes for the ONT to hand out a new lease.

**What you lose while on fallback:** OPNsense firewall rules, DHCP reservations that weren't copied to the eero, Pi-hole as the DHCP-advertised DNS (unless set in the eero app), and anything on other VLANs once #12 exists.

## Before you need it (do these once)

- [ ] Keep a Cat6a patch cable long enough to reach from the ONT to eero #1 in the rack
- [ ] Write down eero #1's two 10G ports (the WAN side is whichever port faces the ONT; eero auto-detects it **(verify)**)
- [ ] Copy the DHCP reservations from [`network/hosts.yaml`](../../network/hosts.yaml) into the eero app while it's still the router, so they're there after a fallback (eero keeps them while in bridge mode **(verify)**)
- [ ] Confirm the eero app on your phone is signed in to the right network, and that it can change settings over **cellular** (you'll have no Wi-Fi internet mid-fallback)
- [ ] Run this procedure once as a drill and time it

## Procedure

1. **Note the current state.** Take a photo of the rack cabling. You'll undo this later.
2. **Move the WAN cable.** Unplug the cable from the ONT's 10G port to the 6Com media converter. Plug the ONT straight into a 10G port on **eero #1** with the Cat6a patch cable.
3. **Disconnect OPNsense's LAN from the switch.** Unplug the DAC in **Sodola port 5** (X710 `ixl1`). Leave eero #1 in Sodola port 3. The eero is now the only router on the LAN, so wired devices on the switch (NAS, Proxmox host) keep working through it. If OPNsense stayed connected, it and the eero would both hand out DHCP on the same segment.
4. **Switch eero to router mode.** In the eero app (over cellular): Settings → Network settings → DHCP & NAT → **Automatic**. The eeros restart; give it 2–3 minutes. (Menu names change between app versions **(verify)**.)
5. **Wait for the WAN lease.** the ISP hands out the WAN address over DHCP **(verify)**. The ONT may hold the last lease for the OPNsense MAC address. If the eero shows no internet after 5 minutes, power-cycle the ONT (unplug it for 30 seconds).
6. **Check from a phone on Wi-Fi:** gets a 10.20.4.x address, loads a web page, and a speed test is in the expected range.
7. **Wired devices.** Renew the lease on wired devices that use DHCP, or wait for them to renew. Fixed-IP hosts (Proxmox) keep their address because the subnet is the same (10.20.4.0/22). Once VLANs exist (#12), anything not on the untagged LAN has no router during a fallback.
   - **Switch down too?** Plug eero #1's other 10G port straight into the device you need most (usually the NAS) and skip the switch.
8. **Tell the house** that the internet is back but on the fallback.

## Return to OPNsense

1. Get OPNsense healthy first, using the Proxmox console (its LAN is unplugged, so the web UI isn't reachable yet).
2. Set the eero back to **Bridge** in the app (Settings → Network settings → DHCP & NAT → Bridge). Do this before re-cabling so the eero isn't routing when it rejoins the LAN.
3. Move the ONT cable back to the 6Com media converter.
4. Plug the DAC back into Sodola port 5.
5. Power-cycle the ONT if OPNsense doesn't get a WAN lease within 5 minutes (same MAC issue as step 5 above, in reverse).
6. Run the checks in #11's cutover list: DHCP, DNS, internet from wired and Wi-Fi.

## Notes and tradeoffs

- **Why unplug OPNsense's LAN instead of eero #1:** the switch keeps carrying the wired LAN, so the NAS and Proxmox stay reachable. The cost is that the switch stays in the path. If it's the switch that failed, use the direct-cable variant in step 7.
- **Why eero #1:** the fallback should depend on as little as possible. ONT → eero needs no MS-01 and no config you have to remember.
- **Throughput:** eero Max 7 can route the 7 Gbps plan, but some eero features need eero Plus. That doesn't matter for a temporary fallback.
- **Mesh:** eero #2 follows eero #1 into router mode on its own. With its wired run (#18) through the Sodola switch, it keeps wired backhaul because the switch stays up.
