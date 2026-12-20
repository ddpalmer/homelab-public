# Rebuild from zero

> Approved on 2026-12-03. Decisions: [010](decisions/010-rebuild-from-zero.md) (the rebuild approach and the install layer) and [011](decisions/011-nas-on-debian-with-ansible.md) (the NAS on plain Debian, without OMV).
> Drafted with Claude on 2026-12-03. Specs and behavior marked **(verify)** haven't been checked against vendor docs yet.

The whole network is rebuilt with one short household outage, about 30–60 minutes at the final cable swap. The new network is built behind the eero, tested end to end, and then cut over once. Every box is reinstalled from files in this repo straight into its final addresses and VLANs, so nothing is renumbered twice and the flat 10.20.4.0/22 network never has to be migrated.

## Scope and assumptions

- **Rebuilt:** Proxmox on the MS-01, OPNsense, the Sodola config, the NAS (disks included) and the Pis. The eeros go to bridge mode at the cutover.
- **Nothing needs saving** on Proxmox, the NAS or the Pis (confirmed 2026-12-03). Home Assistant was installed but never configured, and the Windows 11 VM is being rebuilt anyway (#27).
- **Kept:** decisions 001 (mergerfs + SnapRAID), 005 (X710 passed through to OPNsense), 006 (Ansible + OpenTofu with S3 remote state), 007 (management on `nic0`, guests on VLAN-aware `vmbr1`, storage VLAN 30) and 009 (GS305 management switch, `10.20.<VLAN>.0/24`, the same last octet per host). [`network/vlans.yaml`](../network/vlans.yaml) and [`network/hosts.yaml`](../network/hosts.yaml) stay the source of truth.
- **Changed:** the NAS runs plain Debian configured by Ansible instead of OMV (decision 011).
- **Hardware is nearly unchanged:** no managed RJ45 switch is coming, so an unmanaged Netgear stays the management switch on Sodola port 1. A GS308 replaces the GS305 for the out-of-band controllers (decision 012).
- **IPv6** stays a later phase ([ideas](ideas.md#ipv6-dual-stack)).

**End state:** OPNsense on the X710 (`ixl0` WAN from the 6Com, `ixl1` trunk to Sodola port 5) routes VLANs 10, 20, 40, 50, 60, 70 and 80. VLAN 30 is storage only and not routed. Proxmox management is 10.20.10.10 on `nic0`. The NAS is `.11` in `mgmt`, `servers` and `storage`. The Pi-holes sit on `servers`, and the eeros bridge Wi-Fi onto `lan` 50.

## What changes from the migration plan

The migration plan ([decision 009, Applying it](decisions/009-ip-addressing-plan.md#applying-it)) cuts over first and renumbers second: OPNsense takes 10.20.4.1 on the flat LAN so the eero rollback stays simple, then each VLAN migrates one at a time. Starting from zero swaps that for a parallel build.

| Migration plan | From zero | Tradeoff |
| --- | --- | --- |
| OPNsense replaces the eero on the flat 10.20.4.0/22; VLANs follow later (#11, then #12) | OPNsense is built behind the eero, with its WAN on a temporary staging VLAN, fully VLANed and tested. One cable swap makes it live. #11 and #12 become one change | One bigger cutover instead of several small ones, but it's tested end to end before the household notices. Rollback is still the eero runbook |
| Every host renumbers twice: flat LAN, then its VLAN | Every host installs at its final IP from `hosts.yaml` | No legacy subnet to retire, and no reservations to move |
| Proxmox management moves from `nic2` to `nic0` live, from the console ([decision 007, Applying it](decisions/007-proxmox-management-on-2g5.md#applying-it)) | The installer puts `vmbr0` on `nic0` at 10.20.10.10; Ansible lays down `vmbr1`, VLAN 30 and the binds | The decision 007 migration and its rollback disappear |
| OPNsense VM made by hand, imported into OpenTofu later (decision 006 bootstrap) | OpenTofu creates the OPNsense and Home Assistant VMs from the start; Ansible configures OPNsense from its first boot | OpenTofu is on the critical path, but there's no live router to break while learning it. The X710 test (#20) stays manual |
| NAS moves to its TX401 in place (#2); writecache plugin fixed or removed (#3) | Fresh Debian built by Ansible, with `enp2s0` = `mgmt`, `enp3s0` = `servers` + `enp3s0.30`. The PSU swap (#14) happens while it's open | #3 becomes moot |
| Sodola VLANs added around live traffic; its management VLAN changed carefully to avoid a lockout | Sodola reset and configured once, port by port, before each host lands on it | The lockout risk shrinks to one controlled step on a laptop |
| eero fallback runbook assumes a flat LAN | Runbook rewritten for VLANs: the eero rescues Wi-Fi internet, wired VLANs stay up locally | Same 10-minute rollback, but wired servers lose internet while on it |

**What doesn't get simpler:** the X710 passthrough test still has to happen inside the return window. The eero still can't tag VLANs, so Wi-Fi IoT isolation (#12) is still open. Dropping OMV loses its web dashboard, so monitoring (#16) has to cover SMART, SnapRAID and disk space.

## Everything from code

Every box is installed unattended from files in the repo, then handed to Ansible or OpenTofu. Packer is worth it for generic Linux VMs and Windows, but neither is on the network's critical path, so it waits for Phase 7.

| Box | Install from code | Then configured by | Packer? |
| --- | --- | --- | --- |
| Proxmox VE host | Automated install ISO built with `proxmox-auto-install-assistant` and an `answer.toml` in the repo: static 10.20.10.10 on `nic0`, every port named by MAC, root SSH key. Supported since PVE 8.2 ([wiki](https://pve.proxmox.com/wiki/Automated_Installation)) | Ansible (#33) | No: Packer builds VM images, not the hypervisor |
| OPNsense VM | OpenTofu creates the VM and attaches the X710; a 5-minute console install from the ISO; then the API user | Ansible (`oxlorg.opnsense`, #32) | Later. Its FreeBSD installer has no cloud-init, so a Packer build types through the menus with `boot_command`, which is brittle. A Phase 7 exercise |
| Home Assistant VM | OpenTofu imports the official HA OS qcow2 image. Ansible unpacks it on the host first: it ships only as `.xz`, which Proxmox can't import | HA's own onboarding after the cutover | No: the vendor image already is the image |
| Windows 11 VM (#27) | OpenTofu creates VM 101, switched off in code until it's needed; a hand install at first, a Packer template later | Ansible (WinRM) or by hand | **Yes, the best Packer target:** `autounattend.xml`, VirtIO drivers, QEMU guest agent, sysprep |
| Talos cluster (#19) | OpenTofu from Talos Image Factory images | `talosctl` and Argo CD | No: the images come from Image Factory |
| Future Debian VMs | OpenTofu clones a Packer-built Debian 13 cloud-init template | Ansible | **Yes, the first Packer exercise:** `proxmox-iso` builder (plugin v1.2.4, [docs](https://developer.hashicorp.com/packer/integrations/hashicorp/proxmox/latest/components/builder/iso)) with a preseed served over `http_directory` |
| NAS | Debian netinst with a preseed file from the repo | Ansible: mergerfs, SnapRAID, Samba, NFS, smartd, Compose (decision 011) | No: one bare-metal box |
| Pi 3B+, Pi 4 | Raspberry Pi OS (Trixie image of 2025-11-24 or later) runs cloud-init: `user-data` and `network-config` generated from `hosts.yaml` onto the boot partition ([Raspberry Pi](https://www.raspberrypi.com/news/cloud-init-on-raspberry-pi-os/)) | Ansible | No: an ARM image builder is a lot of machinery for two Pis |

**Still by hand:** BIOS settings, the OPNsense console install, the Sodola and eero settings (no API), and the first boot from each USB stick. The repo gains an [`install/`](../install/) folder now (the Proxmox `answer.toml`, the NAS preseed, the Pi cloud-init templates) and a `packer/` folder in Phase 7.

## Phased build plan

The eero stays the live router until Phase 6. Its LAN is carried on the Sodola as a temporary **staging VLAN 99** (`eero-legacy`, 10.20.4.0/22, untagged on ports 6 and 8). OPNsense's WAN (`ixl0`, on port 8 today) takes a DHCP lease from the eero, so everything new reaches the internet through double NAT while it's built. 10.20.4.0/22 doesn't overlap any of the 10.20.10–80 subnets, so the two networks never collide. The Proxmox host also uses VLAN 99 for internet access until OPNsense can route for it (Phases 2 and 3). VLAN 99 is deleted at the cutover and never goes in `vlans.yaml`.

Each phase ends on a branch and a PR with the configs it produced. Issues carry a `phase-N` label for their phase, and the pinned Build map issue shows which are ready to work on and what each blocked one waits for, rebuilt automatically from the issues' "blocked by" links.

### Phase 0: Prepare (no downtime)

1. **X710 test first (#20)**, on the current Proxmox, because the return window is the only hard deadline: IOMMU groups, both ports at 10G, a sustained iperf3 run and temperatures. If it fails, return the card and fall back to the decision 002 bridge design before anything else moves. **Done 2026-12-05:** burn-in passed (switch loopback, 9.38 Gbit/s each way, with and without full CPU load) and passthrough verified (a throwaway OPNsense 26.7 live VM saw `ixl0`/`ixl1` with link). The card is kept.
2. **Save what code can't rebuild:** the eero reservations and settings (screenshots) and the Sodola config export.
3. **Settle the decisions the build needs:** how Home Assistant discovers devices across VLANs: settled 2026-12-04 with a second NIC on `lan` ([decision 015](decisions/015-home-assistant-on-lan-and-iot.md)). Wi-Fi IoT isolation can wait.
4. **Control node (#31):** Ansible and OpenTofu in WSL, the age key and [`.sops.yaml`](../.sops.yaml), the S3 state bucket bootstrapped (decision 006), and CI linting on PRs.
5. **Write the code before touching hardware:** the install files (#54), the Proxmox host playbook (#33), OpenTofu for the OPNsense and Home Assistant VMs, the OPNsense playbook that generates interfaces, DHCP reservations and rules from `vlans.yaml` and `hosts.yaml` (#32), the NAS and Pi playbooks, and the Pi-hole Compose stack in `services/pihole/`. Run `tofu validate`, `ansible-lint`, `--syntax-check` and `proxmox-auto-install-assistant validate-answer`.
6. **Media and parts:** USB sticks for the prepared Proxmox ISO, OPNsense, the Debian netinst and the Pi images; the NAS PSU (#14, a Corsair RM750e, installed 2026-12-06); an M.2 NVMe SSD for the NAS OS (#79); a Shelly Plug US Gen4 for the NAS's power (decision 012); a keyboard and monitor for the rack (a fallback once the out-of-band controllers work); a laptop that can take a static address. The out-of-band parts: a JetKVM (arrived 2026-12-07) with a USB power/data splitter, an HDMI dummy plug (a 4-pack arrived 2026-12-07), and the GS308 from the spares, already in place (#63, decision 012).

**Gate:** the X710 passes, the eero and Sodola settings are saved, and the code passes lint.

### Phase 1: Switch and cabling (no downtime)

1. MS-01 `nic1` is in GS308 port 5 since 2026-12-19 (the GS308 replaced the GS305 on 2026-12-04; the JetKVM went into port 3 on 2026-12-08) ([port map](network-plan.md#management-switch-port-map)). From a laptop on it (10.20.10.250/24), back up and then factory-reset the Sodola. Set its password, its management IP 10.20.10.2 on VLAN 10, and the time zone America/New_York.
2. Create VLANs 10, 20, 30, 40, 50, 60, 70, 80 and staging 99. Ports:

    | Port | Final config | Device |
    | --- | --- | --- |
    | 1 | 10 untagged | GS308 management switch |
    | 2 | 20 untagged | Pi 3B+ |
    | 3 | 50 untagged | eero #1, after the cutover |
    | 4 | 20 untagged + 30 tagged | NAS TX401 |
    | 5 | Trunk: every routed VLAN tagged | OPNsense `ixl1` |
    | 6 | 99 untagged, until the cutover | eero LAN via the 6Com |
    | 7 | Trunk: 20/40/50/60/70/80 tagged + 30 tagged (+ 99 tagged until late in Phase 3) | MS-01 `nic2` (`vmbr1`) |
    | 8 | 99 untagged, until the cutover | OPNsense WAN `ixl0` |

3. **Change the switch's management VLAN last, from a port already untagged in VLAN 10** (port 1, through the GS308). This is the one lockout risk.
4. Until a host is rebuilt, leave its port on VLAN 99 so it keeps working on the eero.
5. Export the switch config into the repo (no secrets) and update the port map in [network-plan.md](network-plan.md#sodola-port-map).

**Verify:** the laptop reaches 10.20.10.2; a device on port 6 or 8 gets a 10.20.4.x lease from the eero. **Rollback:** restore the exported config.

### Phase 2: Proxmox host (no household downtime)

1. **Intel AMT first** (decision 012), with the other BIOS settings: in MEBx set a strong password, static 10.20.10.40/24 with gateway 10.20.10.1, and the user-consent setting. The HDMI dummy plug went in on 2026-12-08. From the laptop, MeshCommander should power-cycle the box and show the BIOS over KVM. Check the ME firmware version against Intel's advisories.
2. Unattended Proxmox VE install from the prepared ISO, watched over AMT KVM. It erases the WD SN520 only, with `nic0` as the management NIC at 10.20.10.10/24 and gateway 10.20.10.1 (not routing yet; step 4 gives the host internet another way).
3. Flip Sodola port 7 to its trunk, with VLAN 99 tagged as well.
4. Run the host playbook (`proxmox.yml`, #33), then reboot. It starts with **temporary internet access**, because `mgmt` has no router until OPNsense runs, and the updates and VM images need one: `vmbr1.99` at 10.20.4.30/22 (already `pve`'s address on the eero LAN), with the eero as gateway and DNS. `vmbr0` gets no gateway yet: with two default routes, traffic could go to the one that doesn't work. Then it sets up the rest: repos and updates, the VLAN-aware `vmbr1` and storage VLAN, the web UI and SSH on `mgmt` only, IOMMU options, the ZFS mirror for VM disks (the first run erases the two 990 PROs), the X710's PCI mapping, the VM images, and OpenTofu's limited account.
5. Create OpenTofu's API token by hand and save it in a password manager (command in the playbook README).

**Verify:** AMT answers on <https://10.20.10.40:16993> and the OS doesn't use `nic1`; the UI answers only on <https://10.20.10.10:8006> (`ss -tlnp`); `ip -br link` shows `nic0` and `nic2` up; `ip route` shows one default route, through 10.20.4.1, and `apt update` works; the X710 functions are in their own IOMMU group; `zpool status vmpool` shows a healthy mirror. **Rollback:** reinstall; nothing depends on it yet.

### Phase 3: OPNsense behind the eero (no downtime)

1. `tofu apply -target=proxmox_virtual_environment_vm.opnsense` ([`terraform/proxmox/`](../terraform/proxmox/)) creates the OPNsense VM: the X710 passed through by the resource mapping, first in the boot order. Then run the host playbook with `--tags pinning`, which pins its vCPUs to the P-cores (only `root@pam` may do that), and restart the VM.
2. Console: `ixl0` = WAN (DHCP from the eero on VLAN 99), `ixl1` = LAN parent, root password. **Untick "Block private networks" on WAN while staging**, or the eero's 10.20.4.x upstream is blocked. Re-tick it at the cutover.
3. Create the `ansible` API user and key (sops), then run the playbook: VLAN interfaces on `ixl1`, Kea DHCP and the reservations from `hosts.yaml`, default-deny inter-VLAN rules with the allows from decision 009, outbound NAT on `mgmt`, NTP, and `os-git-backup`. OPNsense's Unbound answers DNS for now.
4. **Move the host to its permanent gateway** once OPNsense routes `mgmt`: set `proxmox_uplink: opnsense` in `host_vars/pve/main.yml` and run the host playbook with `--tags network`. It removes `vmbr1.99` and points the gateway and DNS at 10.20.10.1. Check `apt update`, then remove VLAN 99 from Sodola port 7. If OPNsense breaks before the cutover, putting both back restores the host's internet.
5. `tofu apply` the Home Assistant VM on `vmbr1` from the official HA OS image, with two NICs: tag 50 (`lan`, primary) and tag 60 (`iot`) ([decision 015](decisions/015-home-assistant-on-lan-and-iot.md)). Leave onboarding until after the cutover, when it can see the Wi-Fi devices.

**Verify:** a laptop on each VLAN's access port (or a tagged test VM) gets the right lease or static address, reaches the internet, and is blocked where the rules say. The Sodola clock syncs to 10.20.10.1. **Rollback:** `tofu destroy` and apply again; the eero is untouched.

### Phase 4: NAS (NAS down about a day)

1. The PSU swap (#14) and a new CR2032 CMOS battery were done early, on 2026-12-06. Power control is a Shelly smart plug, not the JetKVM ATX board (decision 012). BIOS settings were re-set by hand the same day and recorded in private BIOS notes (AC Recovery = Power On, which the smart plug relies on; Deep Sleep Control off); re-check them after the BIOS update.
2. Set up the JetKVM (decision 012): static 10.20.10.41/24, cloud relay off, latest firmware. Already connected to the NAS and GS308 port 3, with its local password set (2026-12-08). Mount the Debian netinst ISO as virtual media for the next step.
3. Debian netinst with the repo's preseed on the new OS SSD (#79), booted from the JetKVM's virtual media. `enp2s0` = 10.20.10.11 (SSH only, no gateway); `enp3s0` = 10.20.20.11 with the default gateway; `enp3s0.30` = 10.20.30.11. Flip Sodola port 4 to final.
4. Ansible (decision 011, #55): wipe the four 8TB disks, then build mergerfs (`epmfs`, 50G minimum free) and SnapRAID (3 data + 1 parity); the SanDisk 1TB as the fast volume; the Proxmox Backup Server datastore on one 8TB data disk, outside the mergerfs path ([decision 013](decisions/013-proxmox-backup-server-on-nas.md)).
5. Shares (#4): SMB `win11-backups`, `archive` and active docs. Proxmox backups need no share: they go to PBS in Phase 7a.
6. Run the first `snapraid sync`. Schedule sync and scrub, SMART alerts (#7), hardening (#6), SSH keys and Compose, all through Ansible.

**Verify:** iperf3 at about 9.4 Gbit/s over VLAN 30 (#2); `ip route get 10.20.30.11` on the Proxmox host shows `vmbr1.30`; a test file written over SMB reads back; `snapraid check` passes. **Rollback:** reinstall; there's no data to lose yet.

### Phase 5: DNS (no downtime)

1. Primary Pi-hole on the NAS from `services/pihole/` (#9) with host networking on 10.20.20.11: DNS on `enp3s0` only, the UI on `mgmt` ([decision 014](decisions/014-pihole-host-networking.md)).
2. Pi 3B+ (#10): the WD Blue M.2 is already on its shield (moved from the NAS by 2026-12-07); flash Raspberry Pi OS with cloud-init files from the repo, then Ansible: 10.20.20.12, Pi-hole and nebula-sync. Flip Sodola port 2 to VLAN 20.
3. Point OPNsense DHCP's DNS servers at both Pi-holes. The Pi-holes forward to OPNsense's Unbound as a recursive resolver (this replaces a separate Unbound service in #21).

**Verify:** every VLAN resolves through both Pi-holes; with one stopped, resolution still works. **Rollback:** point DHCP back at OPNsense's Unbound.

### Phase 6: Cutover (household outage, about 30–60 minutes)

Pick an evening, tell the house, and have the eero app working over cellular.

1. Move the ONT cable from the eero WAN port to the 6Com. Move the 6Com's DAC from Sodola port 6 to `ixl0`, the X710's right port, stamped P1 (the DAC that was on port 8 comes out).
2. In OPNsense, re-tick "Block private networks" on WAN. Expect a public DHCP lease. If none arrives within 5 minutes, power-cycle the ONT, which may hold the eero's lease **(verify)**.
3. In the eero app, set DHCP & NAT to Bridge. Patch eero #1's 10G port to Sodola port 3 (VLAN 50). eero #2 stays on wireless mesh until #18.
4. Clients renew into 10.20.50.0/24. Onboard Home Assistant at <http://homeassistant:8123>, set its `iot` NIC to 10.20.60.30/24 with no gateway, and check that Wi-Fi devices show up as discovered (decision 015).
5. Delete VLAN 99 from the switch.

**Verify:** a phone on Wi-Fi gets a `lan` address; a wired speed test comes close to 7 Gbps; DNS goes through the Pi-holes; iperf3 across OPNsense with and without P-core pinning; the OPNsense config is backed up to the NAS. **Rollback:** the [eero fallback runbook](runbooks/eero-fallback.md) (about 10 minutes): ONT back into the eero, router mode, unplug port 5. Wi-Fi comes back; wired VLANs keep working locally without internet. The runbook needs that VLAN-era note before the cutover.

### Phase 7: Platform and services (no household downtime)

Phases 0–6 already cover the foundations: everything rebuilt from Git, a decision record for each choice, IaC with remote encrypted state, VLAN segmentation. Phase 7 pulls the Kubernetes platform forward to right after the cutover, because most of the remaining learning happens there and it's the CKA/CKS practice environment.

**Where each service runs:** anything the house or the lab needs to recover (DHCP, DNS, the monitoring watcher, backups, remote access) stays outside Kubernetes, on OPNsense, the NAS or the Pis. Applications go on the cluster through Argo CD. A broken cluster can't take the network down, which is the same split production platforms use.

| Step | Work | Runs on | Why |
| --- | --- | --- | --- |
| 7a | Proxmox Backup Server on the NAS ([decision 013](decisions/013-proxmox-backup-server-on-nas.md), #68): datastore, prune, verify and backup jobs, the `pbs` storage on Proxmox at 10.20.30.11, NUT (#13), Uptime Kuma (#16 stage 1), Tailscale subnet router (#56) | NAS, Pi 4 | The safety net before experimenting. PBS 4 is built on Debian 13, the NAS's OS |
| 7b | Talos cluster (#19): Cilium, Gateway API, cert-manager, external-dns to Pi-hole, Argo CD, NFS CSI to the NAS | Proxmox VMs, VLAN 80 | CKA practice, and the platform new services land on |
| 7c (#57) | Real TLS: a domain in Route 53, DNS-01 certificates from Let's Encrypt, split DNS on the Pi-holes (`*.lab.<domain>`) | cert-manager; Caddy or Traefik for UIs outside the cluster | No more self-signed warnings |
| 7d (#58) | PR-driven infrastructure: a self-hosted runner, `tofu plan` on PRs and apply on merge, OIDC to AWS; Packer templates; Renovate; gitleaks, Trivy and Checkov in CI | LXC on Proxmox, GitHub Actions | Closes the loop: every infrastructure change is reviewed and applied from a PR ([ideas](ideas.md#cicd-and-devops-learning-projects) CI/CD #2–5) |
| 7e (#16 stage 3) | Observability: kube-prometheus-stack, Loki + Alloy (OpenTelemetry-native) for OPNsense, Proxmox and NAS logs, alerts to ntfy | Cluster; the Pi 4 keeps watching from outside | Metrics, logs and alerts in one Grafana |
| 7f (#59) | Identity and secrets: Authentik or Keycloak for SSO over OIDC (Grafana, Argo CD, Proxmox); OpenBao + External Secrets Operator in the cluster; sops stays for Ansible | Cluster | One login for every UI, and no long-lived secrets in files |
| 7g (#60) | Cluster security for the CKS: Kyverno, Falco, cosign image signing, Istio ambient; Harbor as a scanning registry (optional) | Cluster | The CKS syllabus, in study order |
| 7h (#61) | Off-site backups: restic to S3 (or to a family member's NAS, see [ideas](ideas.md#reciprocal-off-site-backups-with-a-family-member)); Velero for cluster state | NAS, cluster | Completes 3-2-1 backups, with restore drills |
| Later | IPv6 dual stack, WireGuard on OPNsense, the Windows 11 VM (#27, whenever the finance app needs it), the shop link (#15), the eero #2 run (#18), Veeam on the laptops (#8) | — | Driven by hardware or household needs |

**Dashboards are for looking, code is for changing:** Grafana, Scrutiny for SMART history, the SnapRAID daemon's web UI, and a Homepage landing page whose YAML lives in the repo.

**Self-hosted media stays possible later:** the mergerfs pool suits large static media, the NAS keeps Compose and NFS, the cluster has NFS CSI, the MS-01's Iris Xe iGPU stays unassigned for Quick Sync transcoding, and the XPS 8910's x16 slot stays free for an HBA or the 1080 Ti.

After Phase 7a, drill the recovery runbooks once: a fresh install plus the playbook for OPNsense, and the NAS rebuilt from code.

## Where the downtime falls

| Phase | What goes down | How long | Who notices |
| --- | --- | --- | --- |
| 0, 1, 2, 3, 5 | Nothing in use | — | Nobody |
| 4 | NAS | About a day | Nobody (no shares in use yet) |
| 6 | Internet and Wi-Fi for the whole house | 30–60 minutes, plus a brief Wi-Fi drop when the eeros restart in bridge mode | Everyone: do it in an evening window |
| 7 | Individual services as they're added | Minutes each | Rarely |

## Still to settle

- The ISP's DHCP behavior with a new WAN MAC **(verify)**.
- Turn later Phase 7 work into issues as each step starts. The cutover is tracked in #11, which absorbed #12.
