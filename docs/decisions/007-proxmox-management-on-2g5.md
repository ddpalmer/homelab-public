# 007 — Proxmox management on the 2.5GbE port, guests and storage on the onboard SFP+

**Status:** Accepted · 2026-12-02 · amends the host networking in [005](005-opnsense-dedicated-x710.md). Addresses and the `nic0` link speed amended by [009](009-ip-addressing-plan.md). The live migration in Applying it is replaced by a reinstall in [010](010-rebuild-from-zero.md). The `nic1` choice is reversed by [012](012-out-of-band-access.md) (AMT on the management switch)

## Context

Decision 005 put the Proxmox host and all guest VMs on one bridge, `vmbr0`, over the onboard SFP+ 0 (`nic2`). The MS-01 also has two 2.5GbE RJ45 ports that sat unused. With the Sodola switch installed (2026-12-02) there is an RJ45 port free for one of them.

The two 2.5GbE ports are not the same chip:

| Interface | PCI | Chip | Notes |
| --- | --- | --- | --- |
| `nic0` | 58:00.0 | I226-V, right RJ45 | Plain NIC |
| `nic1` | 5b:00.0 | I226-LM, left RJ45 | Carries Intel vPro/AMT out-of-band management (unverified whether AMT is enabled on this unit) |

## Decision

- **`vmbr0` = management** on `nic0` (I226-V, 2.5G) → Sodola port 1 (through the GS305 management switch at 1G since [decision 009](009-ip-addressing-plan.md)). Holds the host IP 10.20.4.30 and the default gateway.
- **`vmbr1` = guests** on `nic2` (onboard X710 SFP+ 1, 10G) → Sodola port 7. VLAN-aware, no host IP on the untagged LAN.
- **`vmbr1.30` = storage VLAN 30**, 10.20.30.0/24, on the same 10G link. The host is 10.20.30.10 and the NAS is 10.20.30.11 (`enp3s0.30` on its TX401, #2; numbers from [decision 009](009-ip-addressing-plan.md)). No gateway: nothing routes in or out, and OPNsense isn't involved. Proxmox storage (NFS/SMB, vzdump) points at 10.20.30.11, so host ↔ NAS traffic stays at 10G.
- **The web UI and SSH listen only on the management IP**: `LISTEN_IP` in `/etc/default/pveproxy` and `ListenAddress` in an sshd drop-in. Both files are checked in next to the interfaces file.
- `nic1` (I226-LM) stays unused. Keeping vPro/AMT off a network port avoids a second, rarely patched management stack on the LAN. *Reversed by [012](012-out-of-band-access.md): AMT goes on `mgmt`, firewalled to admin devices.*
- `nic3` stays spare. If it's ever used, bond it with `nic2` rather than adding it to `vmbr1` as a second bridge port.
- The add-in X710 (01:00.x) stays out of `/etc/network/interfaces` and is passed through to OPNsense by PCI address (decision 005).

The files are templates under [`ansible/playbooks/templates/pve/`](../../ansible/playbooks/templates/pve/): `interfaces.j2`, `pveproxy.j2`, and `sshd-listen.conf.j2`. Ansible deploys them once #33 exists; until then it is copied by hand.

## Why

- **The host stays reachable when guest networking breaks.** A VLAN typo on `vmbr1`, a guest flooding the link, or a bad bridge change no longer cuts off the web UI and SSH.
- **Cleaner VLAN work later (#12).** Management can stay an untagged access port on the trusted VLAN while `vmbr1` becomes a trunk.
- **Common Proxmox layout.** `vmbr0` keeps its installer role (host IP), which matches most guides.

## Tradeoffs

- **Routing decides the path, not the listening address.** Linux sends each packet out the interface whose route matches the destination. With only `vmbr0` holding an IP, all host traffic (vzdump, NFS mounts, ISO uploads) would leave at 2.5G. The storage VLAN gives the NAS's storage address a connected route on `vmbr1.30`, so that traffic takes the 10G link. Everything else (updates, DNS) still follows the default gateway on `vmbr0`, which is fine at 2.5G. The `pveproxy`/`sshd` binds don't move any traffic. They only stop the UI and SSH from answering on the storage address.
- **Use the storage IP, not the hostname.** Proxmox storage entries must name 10.20.30.11. The NAS's hostname resolves to its address on the main LAN, and traffic to that address would go out `vmbr0` at 2.5G.
- **Why a VLAN, not a second IP on the flat LAN.** A second host IP in 10.20.4.0/22 on `vmbr1` puts two interfaces in one subnet, which causes asymmetric routing and ARP confusion. A separate subnet on the same untagged LAN would work without switch changes, but shares the broadcast domain with every guest. VLAN 30 keeps storage traffic isolated and is a small first step toward #12.
- **Switch config by hand.** The Sodola needs VLAN 30 tagged on ports 7 (MS-01 `nic2`) and 4 (NAS TX401), with VLAN 1 still untagged on both (#17). If the switch is reset to defaults, storage traffic stops until the VLAN is re-created. Proxmox storage then shows as offline, while the UI and SSH still work.
- **Binding SSH and the UI to one IP.** If `vmbr0` has no address at boot (a bad interfaces edit, `nic0` down), sshd fails to start and the UI won't answer. Recovery is the console, the same as for any network mistake. This binding is defense in depth: who can reach 10.20.4.30 at all gets enforced by OPNsense rules once #12 lands.
- **Guests move bridges.** Home Assistant (VM 102) is on `vmbr0` today and has to move to `vmbr1`, keeping its MAC so its reservation holds. New VMs must name `vmbr1` explicitly: the `bpg/proxmox` provider and the Proxmox UI both default to `vmbr0`, so a forgotten bridge setting puts a guest on the management network.
- **I226 quirks (unverified, community reports).** Intermittent link drops or slow uploads on the MS-01's I226 ports, fixed by disabling ASPM for them in the BIOS (Advanced → Onboard Devices Settings). Watch for it; change the BIOS only if it shows up.

**Alternative considered:** keep `vmbr0` as the guest bridge on `nic2` and put the host IP on a new bridge on `nic0`. No guest changes, and tool defaults would land guests on the right bridge. Rejected to keep the standard naming, where `vmbr0` is where you find the host.

## Applying it

The host IP moves from `nic2` to `nic0`, so the SSH session doing it may drop. Both ports are on the same switch and subnet, so the IP should answer again within seconds on `nic0`. Do it from the console (keyboard and monitor) or be ready to walk to the rack.

1. `cp /etc/network/interfaces /etc/network/interfaces.bak`, then copy in the repo file and `diff` the two. The only intended changes are the bridge ports and the new `vmbr1`; check the address and gateway match the live file.
2. `ifreload -a`
3. Move Home Assistant: copy the `net0` line from `qm config 102`, change only `bridge=vmbr0` to `bridge=vmbr1`, and pass it to `qm set 102 --net0 '<line>'`. Check it still answers at 10.20.4.45.
4. `ip -br link` shows `nic0` and `nic2` UP; the web UI answers at <https://10.20.4.30:8006>.
5. **Storage VLAN** (once the Sodola has VLAN 30 tagged on ports 4 and 7, and OMV has `enp3s0.30` at 10.20.30.11): `ping 10.20.30.11` from the host, and `ip route get 10.20.30.11` shows `dev vmbr1.30`. Point the NFS/SMB storage entries at 10.20.30.11 (#4).
6. **Bind the UI and SSH:** copy `pveproxy` to `/etc/default/pveproxy` and `10-listen.conf` to `/etc/ssh/sshd_config.d/`. Run `sshd -t`, then `systemctl restart ssh pveproxy spiceproxy`. Check with `ss -tlnp | grep -E ':22|:8006'`: both should show 10.20.4.30, not `*` or `0.0.0.0`.

Rollback: `cp /etc/network/interfaces.bak /etc/network/interfaces && ifreload -a`. For the binds: remove `LISTEN_IP` and `10-listen.conf`, then restart the services.
