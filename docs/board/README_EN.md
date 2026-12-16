# Alveo SN1000 / SN1022 · XCU26 FPGA Pin & Channel Reference (D8–D8S4)

**[中文说明 →](README.md)** · [Project home](../../README_EN.md) · [PCIe topology](../pcie/README_EN.md) · [Board bring-up](../bring-up/README_EN.md) · [Development log](../development/README_EN.md)

**QSFP2 is PORT 0.** Follow `qsfp_*[3:0]` through four GTM lanes to `cmac_port[0]`, CMAC0 and host endpoint 0 on `pcie_*[7:0]`. QSFP1 uses four GTY lanes on `qsfp_*[7:4]`, CMAC1 and host endpoint 1. Each device has a local PF0 and QID 0. Read [BAR2 + `0x500C`](../../d8/p9/src/utility/d8_endpoint.sv#L476-L479) to identify the port.

This guide covers the public D8–D8S4 designs for `xcu26-vsva1365-2L-e`. Tables distinguish RTL, IP and XDC definitions from observations on the test card. Unconfirmed entries need further checks. Pin numbers refer to FPGA package balls.

> **Check VCCINT before loading a bitstream or starting traffic.** D8–D8S4 use the 0.85 V timing model. This card still read 0.721 V after DS12 went out. If the rail is near 0.72 V or its state is unknown, stop and check the [bring-up notes](../bring-up/README_EN.md).

---

## 1. XDC Constraint Accounting · 124 Explicit Package Balls

The four [AU45N constraints](../../d8/p9/constr/au45n/) are shared by [D8](../../d8/dual_x8/link.tcl#L29-L30), [D8S3](../../d8s3/flow/link.tcl#L33-L34) and [D8S4](../../d8s4/flow/link.tcl#L33-L34).

- [`pins.xdc`](../../d8/p9/constr/au45n/pins.xdc) (loaded as `-unmanaged` Tcl so conditional `if` blocks execute): assigns **122** unique explicit package balls (`PACKAGE_PIN`). Commented-out QSPI Flash lines at the bottom (`#L220-L228`, `spi_flash_*`) and commented-out legacy GTM lines (`#L133-L151`) are inactive and excluded here.
- [`n6_clock.xdc`](../../d8/p9/constr/au45n/n6_clock.xdc#L1-L3): assigns **2** unique explicit package balls (`sysclk_300_p` / `sysclk_300_n`).
- [`timing.xdc`](../../d8/p9/constr/au45n/timing.xdc#L18-L29) and [`general.xdc`](../../d8/p9/constr/au45n/general.xdc#L18-L27): specify PCIe reference clock periods, cross-clock datapath bounds, and `SPIx4` (`1.8 V`, `72.9 MHz`) bitstream properties without adding package pin locations.

| Interface group | Explicit balls | Breakdown (directions from the FPGA perspective) | Listed in `pin_map.txt` | Basis |
|---|---:|---|---:|---|
| PCIe (2 host + internal Arm) | 88 | Host slot `0..15` RX/TX P/N (`64`) + internal Arm `16..23` RX/TX P (`16`) + refclks `[2:0]` P/N (`6`) + `PERST#` `[1:0]` (`2`) | 88 / 88 | `RTL-defined` |
| Optical data & reference clocks | 30 | `QSFP2` GTM `[3:0]` RX/TX P (`8`) + `QSFP1` GTY `[7:4]` RX/TX P/N (`16`) + GTM refclks (`4`) + GTY refclk `[1]` P/N (`2`) | 22 / 30 | `RTL-defined` |
| Board management (CMS satellite) | 4 | `satellite_gpio[1:0]` inputs (`2`) + `satellite_uart_0_rxd` input (`1`) + `satellite_uart_0_txd` output (`1`) | 0 / 4 | `RTL-defined` |
| System clock | 2 | `sysclk_300_p / sysclk_300_n` differential inputs (`2`) | 0 / 2 | `RTL-defined` |
| **Total** | **124** | **`122` in `pins.xdc` (including 6 conditional optical refclk pins) + `2` in `n6_clock.xdc`** | **110 / 124** | — |

Keep four rules in mind when reading the pin tables below:

1. [pin_map.txt](../../d8/dual_x8/phy/t1/pin_map.txt) lists 176 package balls with their function and site. It covers 110 of the 124 assignments here. The eight QSFP2 GTM data pins, four management pins and two system clock pins have XDC assignments but no entries in that file. Their bank and site fields are left blank. This comparison checks design files, not physical continuity.
2. **Differential pairs are listed P / N.** For QSFP2 data lanes 0–3 and Arm PCIe data lanes 16–23, both polarities exist in RTL. Only P has an explicit package assignment. A dash marks an omitted assignment. It does not indicate an open connection. Check the implemented pair in Vivado instead of guessing the N ball.
3. **FPGA-centric signal directions**: Every direction is stated **from the FPGA's perspective**—transceiver `RX`, reference and system clocks, `PERST#` resets, `satellite_uart_0_rxd`, and `satellite_gpio[1:0]` are `IN`; transceiver `TX` and `satellite_uart_0_txd` are `OUT`.
4. **Top-level port stability across overlays**: [`d8/p9/src/open_nic_shell.sv`](../../d8/p9/src/open_nic_shell.sv#L5-L84) and [`d8s3/src/open_nic_shell.sv`](../../d8s3/src/open_nic_shell.sv#L5-L90) (reused directly by `D8S4`) expose the exact same top-level physical port names, vector widths, and slice indices.

---

## 2. Dual 100GbE Optical Transceivers & Reference Clocks (30 Explicit Balls)

### 2.1 Front-Panel Cage to RTL Instance Mapping

Inside [`open_nic_shell.sv`](../../d8s3/src/open_nic_shell.sv#L49-L90), the `genvar i = 0, 1` loop generates `cmac_port[i]`, slicing `qsfp_*[4*i +: 4]` into each port's CMAC subsystem alongside its dedicated PCIe endpoint:

| Bracket label | Logical port / `CMAC_ID` | Top-level data slice | Transceiver type & CMAC | Per-lane rate / MAC clock | Paired host endpoint | Evidence status |
|---|---|---|---|---|---|---|
| `QSFP2` | `PORT 0` / `0` | `qsfp_rx*/tx*[3:0]` | 4 × GTM · `CMACE4_X0Y1` | `25.78125 Gb/s` NRZ / `322.265625 MHz` | `d8_host0` (`PCIE4CE4_X0Y1`) | `RTL-defined` + OM4 loopback `Hardware-observed` |
| `QSFP1` | `PORT 1` / `1` | `qsfp_rx*/tx*[7:4]` | 4 × GTY · `CMACE4_X0Y0` | `25.78125 Gb/s` NRZ / `322.265625 MHz` | `d8_host1` (`PCIE4CE4_X0Y0`) | `RTL-defined` + OM4 loopback `Hardware-observed` |

Do not confuse line/MAC rates with GT reference clocks: `25.78125 Gb/s` NRZ is the per-lane CAUI-4 serial rate and `322.265625 MHz` is the CMAC datapath clock (`gt_txusrclk2` / `cmac_clk`). In the IP generation scripts ([`cmac_usplus_0_au45n.tcl`](../../d8/p9/src/cmac_subsystem/vivado_ip/cmac_usplus_0_au45n.tcl#L23) and [`cmac_usplus_1_au45n.tcl`](../../d8/p9/src/cmac_subsystem/vivado_ip/cmac_usplus_1_au45n.tcl#L23)), `GT_REF_CLK_FREQ` is configured to `161.1328125 MHz`, while `init_clk` and `drp_clk` run at `125 MHz`. [`timing.xdc`](../../d8/p9/constr/au45n/timing.xdc#L23-L28) constrains asynchronous crossings between each port's `250 MHz` `axis_aclk` and `322.265625 MHz` `cmac_clk` with `set_max_delay -datapath_only` bounds of `4.000 ns` and `3.103 ns`.

### 2.2 Conditional Optical Reference Clocks (6 Explicit Balls)

[`pins.xdc`](../../d8/p9/constr/au45n/pins.xdc#L32-L42) evaluates `set num_ports [llength [get_ports qsfp_refclk_p]]`. Because `qsfp_refclk_p` is `[1:0]` (`num_ports == 2`), both `if` guards execute:

| Top-level signal (`P / N`, `IN`) | Balls (`P / N`) | Bank & package function | `SITE` | Active guard & role | XDC lines |
|---|---|---|---|---|---|
| `dual0_gt_ref_clk_p / _n` | `G10 / G9` | Bank `234` · `MGTREFCLKP/N_234` | `GTM_REFCLK_X0Y1` | `$num_ports >= 1`; feeds `CMAC_ID 0` (`QSFP2`) GTM `dual0` | [`pins.xdc#L35`](../../d8/p9/constr/au45n/pins.xdc#L35), `#L34` |
| `dual1_gt_ref_clk_p / _n` | `J10 / J9` | Bank `233` · `MGTREFCLKP/N_233` | `GTM_REFCLK_X0Y0` | `$num_ports >= 1`; feeds `CMAC_ID 0` (`QSFP2`) GTM `dual1` | [`pins.xdc#L37`](../../d8/p9/constr/au45n/pins.xdc#L37), `#L36` |
| `qsfp_refclk_p[1] / _n[1]` | `P9 / P8` | Bank `231` · `MGTREFCLK0P/N_231` | `GTYE4_COMMON_X0Y7` | `$num_ports >= 2`; feeds `CMAC_ID 1` (`QSFP1`) GTY quad | [`pins.xdc#L41`](../../d8/p9/constr/au45n/pins.xdc#L41), `#L40` |
| `qsfp_refclk_p[0] / _n[0]` | `— / —` | `—` | `—` | Declared on top level and passed to `cmac_port[0]`, unused inside `CMAC_ID 0`, **no ball assigned** | — |

### 2.3 Optical Data Lanes (24 Explicit Balls) and Conditional `GTM_DUAL` Relocation

| Cage / Port | Top-level slice | RX `IN` balls (`P / N`) | TX `OUT` balls (`P / N`) | Bank & package function (RX / TX) | `SITE` | XDC lines |
|---|---:|---|---|---|---|---|
| `QSFP2` / `PORT 0` | `qsfp_*[0]` | `A13 / —` | `C15 / —` | `—` | `—` (GTM) | [`pins.xdc#L156-L157`](../../d8/p9/constr/au45n/pins.xdc#L156-L157) |
| `QSFP2` / `PORT 0` | `qsfp_*[1]` | `A16 / —` | `C18 / —` | `—` | `—` (GTM) | [`pins.xdc#L158-L159`](../../d8/p9/constr/au45n/pins.xdc#L158-L159) |
| `QSFP2` / `PORT 0` | `qsfp_*[2]` | `A7 / —` | `C9 / —` | `—` | `—` (GTM) | [`pins.xdc#L160-L161`](../../d8/p9/constr/au45n/pins.xdc#L160-L161) |
| `QSFP2` / `PORT 0` | `qsfp_*[3]` | `A10 / —` | `C12 / —` | `—` | `—` (GTM) | [`pins.xdc#L162-L163`](../../d8/p9/constr/au45n/pins.xdc#L162-L163) |
| `QSFP1` / `PORT 1` | `qsfp_*[4]` | `K4 / K3` | `J7 / J6` | Bank `231` · `MGTYRXP/N0_231`, `MGTYTXP/N0_231` | `GTYE4_CHANNEL_X0Y28` | [`pins.xdc#L170-L171`](../../d8/p9/constr/au45n/pins.xdc#L170-L171), `#L178-L179` |
| `QSFP1` / `PORT 1` | `qsfp_*[5]` | `J2 / J1` | `H5 / H4` | Bank `231` · `MGTYRXP/N1_231`, `MGTYTXP/N1_231` | `GTYE4_CHANNEL_X0Y29` | [`pins.xdc#L172-L173`](../../d8/p9/constr/au45n/pins.xdc#L172-L173), `#L180-L181` |
| `QSFP1` / `PORT 1` | `qsfp_*[6]` | `G2 / G1` | `G7 / G6` | Bank `231` · `MGTYRXP/N2_231`, `MGTYTXP/N2_231` | `GTYE4_CHANNEL_X0Y30` | [`pins.xdc#L174-L175`](../../d8/p9/constr/au45n/pins.xdc#L174-L175), `#L182-L183` |
| `QSFP1` / `PORT 1` | `qsfp_*[7]` | `E2 / E1` | `F5 / F4` | Bank `231` · `MGTYRXP/N3_231`, `MGTYTXP/N3_231` | `GTYE4_CHANNEL_X0Y31` | [`pins.xdc#L176-L177`](../../d8/p9/constr/au45n/pins.xdc#L176-L177), `#L184-L185` |

Two implementation details govern `PORT 0` (`QSFP2`):

- **Conditional `GTM_DUAL` `LOC` swap (`RTL-defined`)**: [`cmac_usplus_0_au45n.tcl`](../../d8/p9/src/cmac_subsystem/vivado_ip/cmac_usplus_0_au45n.tcl#L29-L33) initially configures `LANE1..2` on `X0Y0` and `LANE3..4` on `X0Y1`. Lines [`48–55` of `pins.xdc`](../../d8/p9/constr/au45n/pins.xdc#L48-L55) look up `.../i_cmac_usplus_0_gtm/inst/dual0/gtm_dual_inst` and `.../dual1/gtm_dual_inst`; **only if both cells resolve** does the script `unplace_cell` both instances and relocate `dual0` to **`GTM_DUAL_X0Y1`** and `dual1` to **`GTM_DUAL_X0Y0`** (matching `G10/G9` at `GTM_REFCLK_X0Y1` and `J10/J9` at `GTM_REFCLK_X0Y0`; `bit.tcl` re-verifies both `LOC` properties before writing a bitstream).
- **Keep four lane-numbering spaces distinct**: Never conflate (1) 0-based RTL vector indices (`qsfp_rxp[3:0]` / `gt0..gt3`), (2) GTM Dual primitive channels (`GTM_DUAL_X0Y1`/`X0Y0` `CH0/CH1`), (3) 1-based optical module / MPO fiber channels (`CH1..CH4`), and (4) RS-FEC logical lanes (`FEC lane 0..3`, dynamically deskewed and reported via `stat_rx_rsfec_lane_mapping`). During the [`D8S2` cold-boot idle captures](../../d8s2/README_EN.md) where `lane_map` read `0xD8` under that specific route, symbol errors on `FEC lane 0` mapped to **`QSFP2` RX `CH1`** (`Hardware-observed` for that build and alignment state only—not a static identity across arbitrary builds or FEC alignments).

---

## 3. PCIe Lanes, Reference Clocks & Resets (88 Explicit Balls)

### 3.1 Three x8 Root Paths, Reference Clocks, and `PERST#` Sharing

Top-level buses `pcie_rxp/n[23:0]` and `pcie_txp/n[23:0]` divide into two 8-lane host edge-connector links (requiring **`x8+x8` slot bifurcation** in the host BIOS) plus one 8-lane internal board link reserved for the onboard Arm SoC (see [`../pcie/README_EN.md`](../pcie/README_EN.md)). All three PCIe reference clocks are constrained to a **`10.000 ns` period (100 MHz)** in [`timing.xdc`](../../d8/p9/constr/au45n/timing.xdc#L18-L20), with `set_false_path` applied to `pcie_rstn`:

| Endpoint role | RTL instance / QDMA IP | Hard block `LOC` | Top-level slice | GTY channel mapping rule | Refclk balls (`P / N`, `IN`) & `SITE` | `PERST#` ball (`IN`) & `SITE` |
|---|---|---|---|---|---|---|
| Host 0 (`PORT 0` ↔ `QSFP2`) | `cmac_port[0].ep` / `d8_host0` | `PCIE4CE4_X0Y1` | `pcie_*[7:0]` (slot `0..7`) | `n=0..7` → `GTYE4_CHANNEL_X0Y(15−n)` | `pcie_refclk_p/n[0]`: `AF8 / AF7`<br>Bank `227` (board `REFCLK1`) · `GTYE4_COMMON_X0Y3` | `pcie_rstn[0]`: `AK18` (`LVCMOS18`)<br>Bank `65` · `IOB_X0Y103` (**shared by both hosts**) |
| Host 1 (`PORT 1` ↔ `QSFP1`) | `cmac_port[1].ep` / `d8_host1` | `PCIE4CE4_X0Y0` | `pcie_*[15:8]` (slot `8..15`) | `n=8..15` → `GTYE4_CHANNEL_X0Y(15−n)` | `pcie_refclk_p/n[1]`: `AL10 / AL9`<br>Bank `225` (board `REFCLK0`) · `GTYE4_COMMON_X0Y1` | Shared `AK18` via top-level `IBUF slot_reset` |
| Onboard Arm (reserved, internal) | `arm_inst` / `qdma_no_sriov_1` | `PCIE4CE4_X0Y2` | `pcie_*[23:16]` (internal `0..7`) | `n=16..23` → `GTYE4_CHANNEL_X0Y(n)` | `pcie_refclk_p/n[2]`: `AC10 / AC9`<br>Bank `228` · `GTYE4_COMMON_X0Y4` | `pcie_rstn[1]`: `AJ17` (`LVCMOS18`)<br>Bank `65` · `IOB_X0Y100` (dedicated `IBUF`) |

The IP Tcl scripts use `PCIE4C_X0Y*` for `CONFIG.pcie_blk_locn`. The [netlist check](../../d8/dual_x8/phy/review.tcl#L148-L151) reads `LOC` on the `PCIE4CE4` primitive. The table uses the latter spelling. Both follow the same Y order (host 0, host 1, Arm → 1, 0, 2).

- **Per-endpoint `PF0` / `QID 0` and link speed**: Host 0 and Host 1 each expose a single `PF0` (`10EE:9048`, FLR disabled, 16 MiB 64-bit `BAR2`, 512-bit AXIS @ 250 MHz) starting at local `QID 0`, so host tools must select the PCIe device before addressing `QID 0`. Both cores advertise **Gen4 x8** (`16.0 GT/s`, `RTL-defined`), negotiated **dual Gen3 x8** on the current `x8+x8` test host (`Hardware-observed`), and remain **`Unconfirmed`** at dual Gen4 x8.
- [Arm bridge](../../d8/p9/src/d8_arm.sv#L27-L51) returns fixed identification words over AXI-Lite. H2C ready and C2H valid are tied low. Arm traffic handling remains undeveloped.
- **Breakdown of the 88-pin script check**: [`d8/dual_x8/phy/verify.py`](../../d8/dual_x8/phy/verify.py#L102-L139) (`verify_board`) validates **`88 = 64 + 16 + 6 + 2`** `pcie_*` `PACKAGE_PIN` assignments in `pins.xdc` against `pin_map.txt` and `timing.xdc` (`64` host slot RX/TX P/N balls + `16` Arm RX/TX P balls + `6` PCIe refclk P/N balls + `2` `PERST#` balls; [`review.tcl`](../../d8/dual_x8/phy/review.tcl#L228-L254) re-audits netlist connectivity post-link/route).
  - Refclk and reset XDC lines: `pcie_refclk_n/p[0]` at [`pins.xdc#L22-L23`](../../d8/p9/constr/au45n/pins.xdc#L22-L23); `pcie_refclk_n/p[1]` at [`#L25-L26`](../../d8/p9/constr/au45n/pins.xdc#L25-L26); `pcie_rstn[0]` (`IO_T3U_N12_PERSTN0_65`) at [`#L29-L30`](../../d8/p9/constr/au45n/pins.xdc#L29-L30); `pcie_rstn[1]` (`IO_L23N_T3U_N9_PERSTN1_I2C_SDA_65`) at [`#L189-L190`](../../d8/p9/constr/au45n/pins.xdc#L189-L190); `pcie_refclk_n/p[2]` at [`#L192-L193`](../../d8/p9/constr/au45n/pins.xdc#L192-L193).

### 3.2 Host Endpoint 0 Data Lanes · Slot Lanes `0..7` (`PCIE4CE4_X0Y1`, 32 Balls)

Top-level indices `n = 0..7` step in descending GTY channel order `GTYE4_CHANNEL_X0Y(15 − n)` (`X0Y15` down to `X0Y8`):

| Top-level index `n` | RX `IN` balls (`P / N`) | TX `OUT` balls (`P / N`) | Bank & package pin function | `SITE` | `pins.xdc` lines (RX / TX) |
|---:|---|---|---|---|---|
| `pcie_*[0]` | `AF4 / AF3` | `AD8 / AD7` | Bank `227` · `MGTYRX*/TX*3_227` | `GTYE4_CHANNEL_X0Y15` | `#L63,#L62` / `#L95,#L94` |
| `pcie_*[1]` | `AG2 / AG1` | `AE6 / AE5` | Bank `227` · `MGTYRX*/TX*2_227` | `GTYE4_CHANNEL_X0Y14` | `#L77,#L76` / `#L109,#L108` |
| `pcie_*[2]` | `AJ2 / AJ1` | `AG6 / AG5` | Bank `227` · `MGTYRX*/TX*1_227` | `GTYE4_CHANNEL_X0Y13` | `#L79,#L78` / `#L111,#L110` |
| `pcie_*[3]` | `AK4 / AK3` | `AH4 / AH3` | Bank `227` · `MGTYRX*/TX*0_227` | `GTYE4_CHANNEL_X0Y12` | `#L81,#L80` / `#L113,#L112` |
| `pcie_*[4]` | `AL2 / AL1` | `AJ6 / AJ5` | Bank `226` · `MGTYRX*/TX*3_226` | `GTYE4_CHANNEL_X0Y11` | `#L83,#L82` / `#L115,#L114` |
| `pcie_*[5]` | `AM4 / AM3` | `AL6 / AL5` | Bank `226` · `MGTYRX*/TX*2_226` | `GTYE4_CHANNEL_X0Y10` | `#L85,#L84` / `#L117,#L116` |
| `pcie_*[6]` | `AN2 / AN1` | `AN6 / AN5` | Bank `226` · `MGTYRX*/TX*1_226` | `GTYE4_CHANNEL_X0Y9` | `#L87,#L86` / `#L119,#L118` |
| `pcie_*[7]` | `AR2 / AR1` | `AP4 / AP3` | Bank `226` · `MGTYRX*/TX*0_226` | `GTYE4_CHANNEL_X0Y8` | `#L89,#L88` / `#L121,#L120` |

### 3.3 Host Endpoint 1 Data Lanes · Slot Lanes `8..15` (`PCIE4CE4_X0Y0`, 32 Balls)

Top-level indices `n = 8..15` continue `GTYE4_CHANNEL_X0Y(15 − n)` from `X0Y7` down to `X0Y0` (`pins.xdc` lists `[10..15]` ahead of `[1..9]` lexicographically; rows below are sorted numerically with exact line numbers preserved):

| Top-level index `n` | RX `IN` balls (`P / N`) | TX `OUT` balls (`P / N`) | Bank & package pin function | `SITE` | `pins.xdc` lines (RX / TX) |
|---:|---|---|---|---|---|
| `pcie_*[8]` | `AT4 / AT3` | `AP8 / AP7` | Bank `225` · `MGTYRX*/TX*3_225` | `GTYE4_CHANNEL_X0Y7` | `#L91,#L90` / `#L123,#L122` |
| `pcie_*[9]` | `AU6 / AU5` | `AR6 / AR5` | Bank `225` · `MGTYRX*/TX*2_225` | `GTYE4_CHANNEL_X0Y6` | `#L93,#L92` / `#L125,#L124` |
| `pcie_*[10]` | `AT8 / AT7` | `AR10 / AR9` | Bank `225` · `MGTYRX*/TX*1_225` | `GTYE4_CHANNEL_X0Y5` | `#L65,#L64` / `#L97,#L96` |
| `pcie_*[11]` | `AU10 / AU9` | `AT12 / AT11` | Bank `225` · `MGTYRX*/TX*0_225` | `GTYE4_CHANNEL_X0Y4` | `#L67,#L66` / `#L99,#L98` |
| `pcie_*[12]` | `AU14 / AU13` | `AR14 / AR13` | Bank `224` · `MGTYRX*/TX*3_224` | `GTYE4_CHANNEL_X0Y3` | `#L69,#L68` / `#L101,#L100` |
| `pcie_*[13]` | `AT16 / AT15` | `AR18 / AR17` | Bank `224` · `MGTYRX*/TX*2_224` | `GTYE4_CHANNEL_X0Y2` | `#L71,#L70` / `#L103,#L102` |
| `pcie_*[14]` | `AU18 / AU17` | `AT20 / AT19` | Bank `224` · `MGTYRX*/TX*1_224` | `GTYE4_CHANNEL_X0Y1` | `#L73,#L72` / `#L105,#L104` |
| `pcie_*[15]` | `AU22 / AU21` | `AR22 / AR21` | Bank `224` · `MGTYRX*/TX*0_224` | `GTYE4_CHANNEL_X0Y0` | `#L75,#L74` / `#L107,#L106` |

### 3.4 Reserved Internal Arm PCIe Data Lanes · Lanes `16..23` (`PCIE4CE4_X0Y2`, 16 Explicit Balls)

Unlike the reversed host slot lanes, internal Arm lanes `n = 16..23` map in ascending order `GTYE4_CHANNEL_X0Y(n)` (`X0Y16` through `X0Y23`, with child IP GT `LOC` disabled and only `P` balls explicitly constrained in `pins.xdc`):

| Top-level index `n` | RX `IN` balls (`P / N`) | TX `OUT` balls (`P / N`) | Bank & `P`-pad package function | `SITE` | `pins.xdc` lines (RXP / TXP) |
|---:|---|---|---|---|---|
| `pcie_*[16]` | `AE2 / —` | `AD4 / —` | Bank `228` · `MGTYRXP0_228`, `MGTYTXP0_228` | `GTYE4_CHANNEL_X0Y16` | `#L196` / `#L197` |
| `pcie_*[17]` | `AC2 / —` | `AC6 / —` | Bank `228` · `MGTYRXP1_228`, `MGTYTXP1_228` | `GTYE4_CHANNEL_X0Y17` | `#L198` / `#L199` |
| `pcie_*[18]` | `AB4 / —` | `AB8 / —` | Bank `228` · `MGTYRXP2_228`, `MGTYTXP2_228` | `GTYE4_CHANNEL_X0Y18` | `#L200` / `#L201` |
| `pcie_*[19]` | `AA2 / —` | `AA6 / —` | Bank `228` · `MGTYRXP3_228`, `MGTYTXP3_228` | `GTYE4_CHANNEL_X0Y19` | `#L202` / `#L203` |
| `pcie_*[20]` | `Y4 / —` | `Y8 / —` | Bank `229` · `MGTYRXP0_229`, `MGTYTXP0_229` | `GTYE4_CHANNEL_X0Y20` | `#L204` / `#L205` |
| `pcie_*[21]` | `W2 / —` | `W6 / —` | Bank `229` · `MGTYRXP1_229`, `MGTYTXP1_229` | `GTYE4_CHANNEL_X0Y21` | `#L206` / `#L207` |
| `pcie_*[22]` | `V4 / —` | `U7 / —` | Bank `229` · `MGTYRXP2_229`, `MGTYTXP2_229` | `GTYE4_CHANNEL_X0Y22` | `#L208` / `#L209` |
| `pcie_*[23]` | `U2 / —` | `R7 / —` | Bank `229` · `MGTYRXP3_229`, `MGTYTXP3_229` | `GTYE4_CHANNEL_X0Y23` | `#L210` / `#L211` |

---

## 4. System Clock & Board Management (CMS Satellite) Pins (6 Explicit Balls)

None of these six pins appear in `pin_map.txt`; only properties explicitly present in XDC and RTL are listed below:

| Top-level signal | Ball(s) | FPGA dir | I/O standard & drive | Clock constraint & role in D8–D8S4 | XDC source |
|---|---|---|---|---|---|
| `sysclk_300_p / sysclk_300_n` | `AK23 / AL23` | `IN` | `LVDS` | `create_clock -name n6_sysclk -period 3.333` (300 MHz); drives `MMCME4_BASE` (`×5 / ÷12`) to generate the free-running `125 MHz` board/SysMon domain | [`n6_clock.xdc#L1-L3`](../../d8/p9/constr/au45n/n6_clock.xdc#L1-L3) |
| `satellite_gpio[0]` | `AM17` | `IN` | `LVCMOS18` | Satellite controller GPIO input 0 (no host reset path) | [`pins.xdc#L214`](../../d8/p9/constr/au45n/pins.xdc#L214) |
| `satellite_gpio[1]` | `AL18` | `IN` | `LVCMOS18` | Satellite controller GPIO input 1 (no host reset path) | [`pins.xdc#L215`](../../d8/p9/constr/au45n/pins.xdc#L215) |
| `satellite_uart_0_rxd` | `AK21` | `IN` | `LVCMOS18` | Satellite UART RX into FPGA (`115200 8E1` replies from board controller) | [`pins.xdc#L217`](../../d8/p9/constr/au45n/pins.xdc#L217) |
| `satellite_uart_0_txd` | `AJ21` | `OUT` | `LVCMOS18`, `DRIVE 4` | Satellite UART TX from FPGA (`115200 8E1` requests to board controller) | [`pins.xdc#L218`](../../d8/p9/constr/au45n/pins.xdc#L218) |

Keep two management boundaries clear when extending board-control logic:

- **The two satellite GPIOs are inputs.** D8S1–D8S4 synchronize them into the 50 MHz domain. Driving AM17 or AL18 cannot change module power. These designs query the controller over UART (TX AJ21, RX AK21). D8S2 and later can request changes to `LPMode` over that link.
- [D8](../../d8/p9/src/d8_management.sv) uses the CMS wrapper. [D8S1](../../d8s1/src/d8_management.sv) stays silent at boot and supports five fixed read queries via GPR1. [D8S2](../../d8s2/src/d8_management.sv) and [D8S3/D8S4](../../d8s3/src/d8_management.sv) use the `s2_init` sequencer and a read-only GPR2 window. Neither host QDMA controls the satellite UART reset.
