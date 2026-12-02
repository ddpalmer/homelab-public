# 004 — Sodola SL-SWTGW2C48NS as the house core switch

**Status:** Accepted (ordered 2026-11-28) · supersedes the CRS312 recommendation

## Context

Requirements: 1U 19", ≥3 SFP+ (MS-01, shop BiDi, spare), native 10GBASE-T for the NAS and 2× eero, VLANs. PoE dropped (cameras may bring their own PoE switch). The MikroTik CRS312-4C+8XG-RM (~$699–720) was the leading pick. A Cyber Monday deal put the Sodola SL-SWTGW2C48NS at $186.99.

## Decision

Buy the Sodola now (4× 10GBASE-T + 8× SFP+, basic web-managed VLANs), plus 2× 10Gtek 2 m DACs.

## Consequences

- OPNsense can go live wired from the start (MS-01 → switch via DAC), so the SM5310-T-in-MS-01 interim isn't needed
- Only 4 RJ45 ports. A 5th RJ45 device needs an SFP+ RJ45 module or a downstream switch
- Basic management UI and an uncertain firmware/security track record: change the default `admin/admin`, keep management on a trusted VLAN, and watch for firmware updates
- Has a fan (fine in the closet)
- Upgrade path: the CRS312 (or similar) if RJ45 needs or management features outgrow it
