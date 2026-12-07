# 014 — Pi-hole on the NAS uses host networking

**Status:** Accepted · 2026-12-04 · settles the host-or-macvlan question in [009](009-ip-addressing-plan.md) and #9 · builds on [011](011-nas-on-debian-with-ansible.md) (plain Debian on the NAS). Applied in the [rebuild](../rebuild-plan.md), Phase 5

## Context

The primary Pi-hole runs in Docker on the NAS (#9), with the secondary on the Pi 3B+ at 10.20.20.12 (#10). Both sit on `servers` VLAN 20, and every client VLAN reaches them through OPNsense. Decision 009 left one question open: should the container share the NAS's address (host networking) or get its own address on the VLAN (macvlan)?

Under OMV, host networking had a port 53 conflict with the host resolver. Plain Debian 13 doesn't run systemd-resolved by default, so that conflict is gone and the choice comes down to design.

Options weighed:

| | Host networking | Macvlan |
| --- | --- | --- |
| DNS address | 10.20.20.11, the NAS's own | 10.20.20.30, with its own MAC |
| Admin UI | Can bind to `mgmt` only (10.20.10.11) | Only on its single `servers` address, unless a second macvlan network is added |
| Host firewall (#6) | Applies like any other service | Bypassed: traffic goes straight to the container |
| The NAS using this Pi-hole | Works | Needs a macvlan "shim" interface, since a macvlan parent can't reach its own children |
| Moving Pi-hole off the NAS later | The DNS address changes | The address moves with it |
| Blast radius if Pi-hole is compromised | Shares the NAS's network stack | Its own network namespace and IP |

## Decision

- **Host networking** (`network_mode: host`) for the Pi-hole stack in `services/pihole/`. Its DNS address is the NAS's 10.20.20.11. The `pihole` entry at 10.20.20.30 leaves `hosts.yaml`.
- **Answer DNS on `enp3s0` only:** `dns.listeningMode = SINGLE` and `dns.interface = enp3s0`. The default, `LOCAL`, refuses queries from subnets the host isn't on, which would drop every client on another VLAN, since they come through OPNsense ([FTL config](https://docs.pi-hole.net/ftldns/configfile/)). `SINGLE` accepts any source, so the host firewall limits who can query it.
- **Web UI on `mgmt` only:** `webserver.port = "10.20.10.11:443s"`, alongside the NAS's other admin UIs.
- **Pi-hole's NTP off:** `ntp.ipv4.active`, `ntp.ipv6.active` and `ntp.sync.active` set to false. The host's time service owns the clock and port 123, and Pi-hole's built-in NTP server would otherwise listen on every host interface.
- **No extra capabilities:** OPNsense's Kea serves DHCP, so the container doesn't need `NET_ADMIN`.
- **The NAS resolves through the secondary Pi-hole and OPNsense,** not through its own container, so the NAS boots and runs Ansible even when the stack is down.
- **OPNsense DHCP hands out 10.20.20.11 and 10.20.20.12** as DNS servers, set in the OPNsense playbook (#32).
- **Settings as `FTLCONF_*` variables** in the Compose file, not in the web UI, so the config lives in the repo. Only the admin password goes in the gitignored `.env`.

## Why

- **One firewall policy for the whole NAS.** The nftables rules from #6 cover Pi-hole like every other service. With macvlan, its traffic would skip them and need separate filtering.
- **The admin UI stays off the client VLAN.** Host networking lets the UI bind to `mgmt` while DNS answers on `servers`. A macvlan container has one address, so its UI would sit on `servers`.
- **Less plumbing.** No shim interface and no pinned MAC, and nothing to debug when the host can't reach its own container.
- **Macvlan's best argument is weak here.** An address that survives a move matters most when DNS settings are scattered across devices. Here they're set in one place in code, so moving Pi-hole later is a one-line change and a playbook run.

## Tradeoffs

- **The DNS address is tied to the NAS.** Moving Pi-hole to a VM or the cluster means changing the DHCP DNS servers, and clients pick up the change only when they renew their leases.
- **Bigger blast radius.** A compromised Pi-hole shares the NAS's network stack and sees all its interfaces, `mgmt` and `storage` included. Mitigations: an unprivileged container with no added capabilities, a current image, and the UI on `mgmt` behind a password.
- **Port collisions are on the host.** Pi-hole's ports (53 and the UI) share the NAS's port space with Samba, PBS and the other UIs, so each service's binds have to be planned. The NTP setting above is one example.
- **Docker's own firewall rules aren't involved,** because host networking publishes no ports. That's a plus, but any other stack that publishes ports still bypasses host rules (#6 covers it).

## Applying it

Rebuild Phase 0 writes `services/pihole/` with these settings. Phase 5 deploys it with Ansible and checks it: a query from a client on each VLAN resolves, `dig @10.20.10.11` and `dig @10.20.30.11` get no answer (`SINGLE` can still bind the wildcard address and filter by interface, so check with queries rather than `ss`), and the UI answers on 10.20.10.11 and not on 10.20.20.11.
