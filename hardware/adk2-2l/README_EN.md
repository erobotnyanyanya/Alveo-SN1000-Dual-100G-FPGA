# SN1000 Two-Layer SmartLynq Adapter · Ordering, BOM & Assembly

**[中文说明 →](README.md)** · [Project home](../../README_EN.md) · [Development log](../../docs/development/README_EN.md) · **[Download fabrication ZIP](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)** · [View BOM](BOM.csv) · [Download BOM](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/BOM.csv)

> [!IMPORTANT]
> **Trim both outer mechanical retention tabs on the Samtec J1 socket before soldering.** Leaving either tab in place prevents the socket from seating on the card. Keep both rows of 30 electrical contacts intact. With the card and host fully powered down, dry-fit the socket to check orientation and insertion depth. Remove it from the card before soldering.

This passive two-layer adapter routes the Alveo SN1000 debug edge fingers directly to a standard `14`-pin (`2.00 mm` pitch) Xilinx SmartLynq JTAG header. Adapted from the original four-layer ADK2 interconnect artwork into a two-layer stackup, the board preserves all `60` `J1`-to-`J3` traces while replacing `J2` with a vertical shrouded `2×7` header. **For direct SmartLynq JTAG use, populate only `J1`, `J2`, `JP1`, and the `JP1` jumper shunt; leave `J3` unpopulated.**

> The 15 November 2026 revision has only passed static geometry and connectivity checks. Fabricator DFM review, physical fit and JTAG programming on this revision remain unverified. See the [development log](../../docs/development/README_EN.md).

## 1. Ordering Bare PCBs

1. Download **[`ADK2-SmartLynq-2L-Gerber.zip`](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)** and upload that archive as-is—do not repack it and do not upload the full Git repository.
2. Drag the ZIP into [PCBWay Quick Order](https://www.pcbway.com/QuickOrderOnline.aspx) or [JLCPCB](https://cart.jlcpcb.com/).
3. Select a standard **2-layer single PCB**, verify the irregular routed board outline and drill alignment in the online CAM viewer against the table below, then choose quantity and submit:

| Parameter | Specification |
|---|---|
| Bounding box & outline | `50.80 × 35.56 mm` overall envelope, routed to the irregular contour in `Gerber_BoardOutlineLayer.GKO` |
| Copper & mask layers | `2` copper layers (`GTL`/`GBL`), solder mask both sides (`GTS`/`GBS`), silkscreen both sides (`GTO`/`GBO`), top paste (`GTP`) |
| Suggested stackup | `FR-4`, `1.6 mm` thickness, `1 oz` outer copper, ENIG finish (adjust thickness or surface finish as needed for your mechanical fit) |
| Plated component holes | `J2`: `14 × Ø0.90 mm` PTH; `JP1`: `2 × Ø1.00 mm` PTH (`Drill_PTH_Through.DRL`) |
| Vias & non-plated holes | `Ø0.305 mm` plated vias (`Drill_PTH_Through_Via.DRL`) plus `5` non-plated holes near `J1` (`Drill_NPTH_Through.DRL`) |

### Check all five non-plated holes near J1

[`ADK2-SmartLynq-2L-Gerber.zip`](ADK2-SmartLynq-2L-Gerber.zip) places all `11` files from [`Gerber/`](Gerber/) at the archive root. **Keep all three `.DRL` drill files** (plated through-holes, vias, and non-plated through-holes) together in the job.

Zoom in on both ends of J1. The [non-plated drill file](Gerber/Drill_NPTH_Through.DRL) contains five features, four of them encoded as G85 slots.

| Tool diameter | Count | Drill coordinates |
|---|---:|---|
| 0.750 mm | 2 | G85 with identical start and end points |
| 0.831 mm | 2 | G85 with 0.005 and 0.006 mm travel |
| 1.270 mm | 1 | Ordinary drill hit |

If a hole disappears, moves or shows up as a long slot, ask the fabricator to check the coordinates before approving the job. The rerouted J2 area uses 0.20 mm trace width and clearance. Have the fabricator check minimum features across the rest of the board.

## 2. Bill of Materials & Hand Assembly

The [`BOM.csv`](BOM.csv) ([direct download](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/BOM.csv)) lists parts for hand-building **one direct-connect SmartLynq adapter**. No pick-and-place centroid file is included; trimming `J1`, soldering the two through-hole headers, and fitting the shunt are manual steps:

| Ref | Qty | Manufacturer & Part | Mounting & Assembly Notes |
|---|---:|---|---|
| `J1` | 1 | [Samtec `MEC5-030-01-L-DV-W1-K-TR`](https://www.samtec.com/products/mec5-030-01-l-dv-w1-k-tr), `60` contacts (`2×30`), `0.50 mm` pitch vertical edge socket | Top SMT. **Trim off both outer mechanical retention tabs before fitting**; keep all 60 contacts intact and dry-fit unpowered first. |
| `J2` | 1 | [Molex `87831-1420`](https://www.molex.com/en-us/products/part-detail/0878311420) (order code `0878311420`), `2×7` vertical shrouded header, `2.00 mm` pitch, **no locating pegs** | Top THT (`Ø0.90 mm` holes). Pin `1` sits on the upper-left square pad with the shroud keyway facing left in top view. Verify both shroud keying and pin numbering if substituting an equivalent header. |
| `JP1` | 1 | Generic `1×2` vertical male pin header, `2.54 mm` pitch | Top THT (`Ø1.00 mm` plated holes). |
| `JP1` shunt | 1 | Removable `2.54 mm` shorting jumper cap | **Install for standalone SmartLynq direct connection**; remove before connecting an official ADK2. |
| `J3` | 0 | `60`-contact, `0.50 mm` pitch flex connector footprint | **Do not populate (DNP)** for direct SmartLynq JTAG. Mating connector, cable assembly, and contact orientation are unverified. |

## 3. J2 Pinout, Jumper Behavior & Connection Sequence

Hold the board in **top view** with `J1` along the top edge and `J2` on the right. On `J2`, the shroud key slot faces **left**, **pin `1` is the upper-left square pad**, and **pin `2` is the upper-right pad**, numbering downward to pins `13` and `14`:

| Odd Pin (Left) | Signal | Even Pin (Right) | Signal |
|---:|---|---:|---|
| `1` | NC | `2` | `VREF` (target JTAG reference rail) |
| `3` | `GND` | `4` | `TMS` |
| `5` | `GND` | `6` | `TCK` |
| `7` | `GND` | `8` | `TDO` |
| `9` | `GND` | `10` | `TDI` |
| `11` | `GND` | `12` | NC |
| `13` | `PGND` (open) | `14` | `SRST` (open) |

### Before applying power

- The bare board leaves JP1 open. Fitting the shunt grounds edge contact A30 for direct SmartLynq use.
- Leave J3 unpopulated for SmartLynq. **Remove the JP1 shunt before using the official ADK2 kit.** J3 requires a matching connector and cable assembly. A bare-ended FFC cannot replace the kit cable directly.
- Pin 2 takes its JTAG voltage reference from the SN1000. Pins 13 and 14 are unconnected on this revision.
- **Power down the host and card completely before changing any connection or moving the jumper.** Connect SmartLynq to J2 with the 14-pin, 2.00 mm cable, then seat J1 on the SN1000 debug edge. Check the fit before powering up.

## Rights & Licensing Scope

The fabrication files and BOM are provided without schematic sources. The original artwork remains the property of its rights holders. The software and RTL licenses in this repository do not cover the fabrication files. See [NOTICE](../../NOTICE.md).
