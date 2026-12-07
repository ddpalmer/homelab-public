# 015 — Home Assistant gets a second NIC on `lan` for discovery

**Status:** Accepted · 2026-12-04 · settles the discovery question in #12 · amends [009](009-ip-addressing-plan.md) (Home Assistant and Win11 addresses). Applied in the [rebuild](../rebuild-plan.md), Phases 3 and 6

## Context

Decision 009 puts Home Assistant (VM 102) on `iot` VLAN 60. The eero can't tag VLANs, so every Wi-Fi device lands on `lan` 50: the printer, Chromecasts, Pico W sensors, phones running the Home Assistant app, and any Matter-over-Wi-Fi gear. `iot` has no devices yet. Almost everything Home Assistant needs to find is on the other side of the router.

Discovery uses link-local multicast and broadcast, which routers don't forward by design:

- mDNS / zeroconf, 224.0.0.251 and ff02::fb, UDP 5353 (Chromecast, ESPHome, HomeKit, Matter, printers)
- SSDP, 239.255.255.250, UDP 1900 (UPnP devices, Sonos, some TVs)
- Vendor UDP broadcasts on their own ports (for example Kasa on 9999, WiZ on 38899)

Discovery is only half the problem. After discovery, many integrations open unicast connections in both directions, and some devices push events back to Home Assistant.

Options weighed:

| | Second NIC on `lan` | Relays on OPNsense | Home Assistant on `lan` only | Add devices by IP |
| --- | --- | --- | --- | --- |
| How it works | VM NICs on `vmbr1` tags 50 and 60 | `os-mdns-repeater` + `os-udpbroadcastrelay`, allows per integration | One NIC, tag 50; add `iot` later | Reservations + allows, no discovery |
| mDNS, SSDP, broadcasts | Native | One relay per protocol or port | Native | None |
| Matter (IPv6 + mDNS) | Works on `lan` | Needs IPv6 routing, a later phase | Works | No |
| Firewall rules to maintain | None for Home Assistant | Per integration, both directions | None | Per device |
| Ready for an IoT SSID | Yes, the `iot` leg is there | Yes | Needs another change | Yes |
| OPNsense sees `lan` ↔ `iot` through Home Assistant | No | Yes | — | Yes |
| Config as code | OpenTofu NICs, one onboarding setting | `uri` calls to the plugin APIs; no `oxlorg.opnsense` modules found **(verify)** | OpenTofu | `hosts.yaml` |

## Decision

- **Two NICs on the Home Assistant VM**, both on `vmbr1` with pinned MACs from `hosts.yaml`:
  - `net0`, tag 50 (`lan`): **10.20.50.30**, a Kea reservation that carries the default gateway and DNS. This is Home Assistant's primary interface, the one users, the app and Matter use.
  - `net1`, tag 60 (`iot`): **10.20.60.30/24**, static with no gateway, set in Home Assistant's network settings (Settings > System > Network, or `ha network update`) at onboarding **(verify the interface names HA OS gives the two NICs)**.
- **The same last octet on both VLANs,** following the multi-homed rule in 009. Win11 (VM 101, not built yet, #27) moves from `lan` .30 to **.31**.
- **The name `homeassistant` resolves to 10.20.50.30.** The OPNsense playbook (#32) writes the host override from the `lan` address.
- **No firewall rules for Home Assistant.** `lan` reaches it on its own subnet. `iot` stays default-deny to the other VLANs, and Home Assistant reaches the internet through `lan`.
- **No mDNS repeater or broadcast relay on OPNsense** for now.

## Why

- **The devices are on `lan`, so Home Assistant goes there.** Every kind of discovery works with no relays, and Matter works without waiting for IPv6.
- **Keeping Home Assistant off `lan` buys little today.** The untrusted devices, cheap Wi-Fi IoT, already share `lan` with the laptops because of the eero. A `lan` leg doesn't make that worse.
- **No per-integration firewall work.** With relays, each new integration means finding its ports and adding allows in both directions. That's a debugging session every time a device is added.
- **The `iot` leg is ready for later.** Wired IoT can go on `iot` now. When a VLAN-capable AP adds an IoT SSID, Wi-Fi IoT moves to `iot` and Home Assistant already lives there.

## Tradeoffs

- **Home Assistant bridges `lan` and `iot` without OPNsense in the path.** A compromised Home Assistant could reach both VLANs, and HA OS runs Docker, which usually turns on IP forwarding **(verify)**. Nothing routes through it unless a device is pointed at it, but OPNsense can't log or block that traffic. Accepted: Home Assistant is the most trusted IoT component and needs to reach these devices anyway. Keep it updated, and keep its UI behind a strong password.
- **The asymmetric routing trap from 009.** A `lan` client that browses to 10.20.60.30 is routed through OPNsense, but Home Assistant answers straight out of its `lan` NIC. OPNsense sees half the conversation and drops it. Use the name, or 10.20.50.30. Don't add a `lan` → `iot` allow to work around it.
- **Two addresses to keep straight.** Integrations for wired IoT devices talk to 10.20.60.30, and everything else uses 10.20.50.30.
- **No relay practice yet.** The OPNsense relays are a good multicast and firewall exercise. They make sense once an IoT SSID exists and there's real traffic to relay between `iot` and `lan`.

**Options not taken:**

- **Relays on OPNsense.** Keeps Home Assistant single-homed and every flow visible to the firewall, at the cost of a relay per protocol, rules per integration, `lan` service names leaking into `iot`, and no Matter until IPv6. Revisit with the IoT SSID.
- **Home Assistant on `lan` only.** Simplest today, but the design changes again when wired IoT or an IoT SSID shows up.
- **Add devices by IP.** Works for many integrations, but not Matter or HomeKit, and new devices are never discovered.

## Applying it

- **Phase 0:** the OpenTofu Home Assistant VM gets two `network_device` blocks on `vmbr1`, `vlan_id` 50 and 60, with `mac_address` from `hosts.yaml`. The OPNsense playbook generates the `lan` reservation and the `homeassistant` host override.
- **Phase 3:** `tofu apply` the VM. Until the cutover, `lan` has no clients, so leave onboarding for later.
- **Phase 6:** once Wi-Fi clients renew into `lan`, onboard Home Assistant at <http://homeassistant:8123>. Set `net1` to 10.20.60.30/24 with no gateway and no DNS, and check that `net0` is the primary interface. Check that the printer and any Chromecasts show up under discovered devices.
