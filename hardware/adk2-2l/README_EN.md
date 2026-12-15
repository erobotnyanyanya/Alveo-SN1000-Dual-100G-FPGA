# SN1000 two-layer SmartLynq adapter

[中文](README.md) · [Project home](../../README_EN.md) · **[Download fabrication ZIP](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)** · [View BOM](BOM.csv) · [Download BOM](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/BOM.csv)

> [!IMPORTANT]
> **Trim both outer retention tabs on the Samtec connector at J1. The connector will not fit with either tab in place.** Leave all 60 electrical contacts intact. Check orientation and seating depth with power disconnected before soldering.

This passive adapter brings the SN1000 debug edge connector out to a 14-pin SmartLynq header. The two-layer layout retains all 60 J1–J3 connections from the four-layer board. Direct SmartLynq operation needs only J1, J2, JP1 and a shunt.

## Ordering bare boards

Upload the [fabrication ZIP](ADK2-SmartLynq-2L-Gerber.zip) as-is to [PCBWay Quick Order](https://www.pcbway.com/QuickOrderOnline.aspx) or [JLCPCB](https://cart.jlcpcb.com/). Select a single two-layer board. Check the CAM preview before choosing quantity and placing the order.

| Item | Specification |
|---|---|
| Outline | 50.80 × 35.56 mm bounding box. Route to the irregular GKO outline. |
| Layers | Two copper layers, mask and silkscreen on both sides, top paste |
| Suggested prototype | FR-4, 1.6 mm, 1 oz external copper, ENIG. Confirm thickness against the actual assembly. |
| Plated component holes | J2 has 14 × 0.90 mm holes. JP1 has 2 × 1.00 mm holes. |
| Other drills | 0.305 mm vias and five non-plated locations near J1 |

The ZIP contains all eleven [fabrication files](Gerber/) at the archive root. Keep all three drill files. The original export uses zero-length or very short G85 slots for some non-plated holes. Check the locations at both ends of J1 for missing, elongated or displaced holes. Ask the fabricator to review any discrepancy. The new J2 routing uses 0.20 mm traces and clearance locally. Other areas retain the original geometry.

## Parts per board

| Ref | Qty | Part | Assembly |
|---|---:|---|---|
| J1 | 1 | [Samtec MEC5-030-01-L-DV-W1-K-TR](https://www.samtec.com/products/mec5-030-01-l-dv-w1-k-tr), 60 contacts, 0.50 mm pitch | Top SMT. Trim both outer retention tabs. |
| J2 | 1 | [Molex 87831-1420](https://www.molex.com/en-us/products/part-detail/0878311420), order code 0878311420 | Vertical shrouded 2×7, 2.00 mm pitch, no locating pegs |
| JP1 | 1 | 1×2 vertical male header, 2.54 mm pitch | Top, through-hole |
| JP1 shunt | 1 | Removable 2.54 mm jumper | Fit for direct SmartLynq use. Remove before connecting ADK2. |
| J3 | 0 | 60-contact, 0.50 mm flex footprint | Leave unpopulated for direct use. |

The [BOM](BOM.csv) covers one hand-assembled adapter. Allow for manual tab trimming, through-hole assembly and shunt placement. No pick-and-place file is supplied.

## Wiring

View the board from the top with J1 above and J2 on the right. J2 pin 1 is the square pad at upper left and pin 2 is at upper right. The key faces left. Check both keying and contact order when substituting parts.

| Odd | Signal | Even | Signal |
|---:|---|---:|---|
| 1 | NC | 2 | VREF |
| 3 | GND | 4 | TMS |
| 5 | GND | 6 | TCK |
| 7 | GND | 8 | TDO |
| 9 | GND | 10 | TDI |
| 11 | GND | 12 | NC |
| 13 | PGND open | 14 | SRST open |

VREF comes from the target JTAG reference. JP1 is open on the bare PCB. The shunt grounds A30. Power down before changing cables or jumpers. Connect SmartLynq through the 14-pin ribbon to J2, then mate J1 with the SN1000 debug edge. Remove the shunt for official ADK2 operation. J3 requires a matching cable assembly and adapter. A bare-ended FFC cannot directly replace the official cable.

The 15 November 2026 revision passed static geometry and connectivity checks. Physical fit, programming and fabricator DFM remain unverified. This directory contains manufacturing files only. Upstream artwork retains its original rights and is outside the repository software license.
