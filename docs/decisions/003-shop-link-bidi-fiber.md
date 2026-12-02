# 003 — 10G BiDi over single-strand fiber to the shop

**Status:** Proposed · 2026-11

## Context

The shop is ~200 ft away. Cable on hand: 2× Corning D3D301EB49R100F (pre-terminated Pushlok, one OS2 strand, outdoor dielectric) joined with a Corning coupler.

## Decision

- 10G BiDi SFP+ optics, bought as a matched upstream/downstream pair from a single vendor.
- Pushlok → SC/APC shroud, then an SC/APC → LC/UPC simplex patch cord at each end.
- Run through ≥1" Sch 40 PVC conduit. The coupler goes somewhere accessible.

## Consequences

- Fiber is dielectric, so the buildings stay electrically isolated (no ground loops or surge path).
- Only one strand means no spare. A damaged run means re-pulling, so leave a pull string in the conduit.
- The fiber trunk carries tagged VLANs (cameras, shop equipment, LAN).
