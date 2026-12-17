# SN1000 PCIe Topology · Splitting One x16 Slot into Dual Gen4 x8 Endpoints

**[中文说明 →](README.md)** · [Project home](../../README_EN.md) · [D8 baseline](../../d8/README_EN.md) · [Development log](../development/README_EN.md) · [Top-level RTL](../../d8/p9/src/open_nic_shell.sv) · [Host link snapshot](../../d8/results/host-links.txt) · [Pin map](../board/README_EN.md)

The [C3 prototype](../../c3/README_EN.md) assigned PF0 and PF1 to separate optical ports on one host QDMA instance. Both functions shared a Gen3 x16 link. Two 100GbE receivers can deliver nearly 200 Gb/s in the card-to-host direction, well past the 126 Gb/s that link can carry after line coding. C3 reached place and route but never ran on the card.

Looking at [Table 1 of Xilinx DS989](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) and the [AMD SN1000 specifications](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html), the other factory host configuration is a **single Gen4 x8** link. Doubling the per-lane rate from 8 GT/s to 16 GT/s across half as many lanes yields the exact same ~`126.0 Gb/s` one-way ceiling—but leaves the upper eight lanes of the x16 edge connector completely idle. Because the `XCU26` has a second Gen4-capable PCIe hard block wired to those upper eight lanes, [`D8`](../../d8/README_EN.md) instantiates both blocks and relies on motherboard `x8+x8` slot bifurcation to give each 100GbE port its own dedicated x8 link and QDMA engine.

## Two host links and a separate x8 link to Arm

[![SN1000 dual 100GbE, two Gen4 x8 host endpoints tested at Gen3 x8 and a reserved Arm x8 link](sn1000-pcie.png)](sn1000-pcie.svg)

The [top level](../../d8/p9/src/open_nic_shell.sv) exposes 24 lanes on `pcie_rxp/n` and `pcie_txp/n`. Solid lines run to the host slot. The dashed line stays on the board. Clock indices below refer to the differential `pcie_refclk_p/n` pairs.

| External / board target | FPGA datapath & hard block | Top-level lanes | Reference clock | Reset source |
|---|---|---|---|---|
| Front-panel `QSFP2` (4 × GTM) | `CMAC0` ↔ [Host 0](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host0_au45n.tcl) · `PCIE4C_X0Y1` | `[7:0]` | `refclk[0]` | Shared slot `PERST#` |
| Front-panel `QSFP1` (4 × GTY) | `CMAC1` ↔ [Host 1](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host1_au45n.tcl) · `PCIE4C_X0Y0` | `[15:8]` | `refclk[1]` | Shared slot `PERST#` |
| Onboard Arm SoC (reserved) | `d8_arm` (`PCIE4C_X0Y2`) | `[23:16]` | `refclk[2]` | Dedicated board reset |

The table uses the IP setting `PCIE4C_X0Y*`. The [netlist check](../../d8/dual_x8/phy/review.tcl#L148-L151) expects `PCIE4CE4_X0Y*` for the primitive LOC.

### Identifying a port

- **Reversed bracket-to-port numbering**: Logical `PORT 0` on lower slot lanes `[7:0]` (`X0Y1`) wires to front-panel **`QSFP2`**, whereas logical `PORT 1` on upper slot lanes `[15:8]` (`X0Y0`) wires to **`QSFP1`**.
- **Select the device first.** Each QDMA 5.1 endpoint has its own PF0 and local QID 0, with FLR disabled. Read [BAR2 offset `0x500C`](../../d8/p9/src/utility/d8_endpoint.sv) to identify the logical port. PCIe enumeration order can change.
- **One reset for both host links.** Each endpoint has a 512-bit, 250 MHz AXI-Stream interface (128 Gb/s at one full beat per cycle) and a 125 MHz control interface. [Each path](../../d8/p9/src/utility/d8_path_epoch.sv) tracks readiness and TX drain independently. Asserting slot `PERST#` resets both endpoints.
- **Arm has its own eight lanes.** [d8_arm.sv](../../d8/p9/src/d8_arm.sv) already instantiates the bridge and returns identification words over AXI-Lite. The [Arm IP configuration](../../d8/p9/src/qdma_subsystem/vivado_ip/qdma_no_sriov_1_au45n.tcl) selects X0Y2. This link contributes no host bandwidth. D8 leaves Arm traffic handling unimplemented.

### Where the second QDMA connects

AMD lists both Gen4 x8 links under [U45N host interfaces](https://www.amd.com/en/products/accelerators/alveo/u45n/a-u45n-p08g-pq-g.html). The [DS1014 block diagram](https://docs.amd.com/r/en-US/ds1014-u45n/Block-Diagram) shows a separate Gen3 x8 link between the FPGA and the LX2162A. Those specifications apply to the U45N.

In [OpenNIC Shell at 940907f](https://github.com/Xilinx/open-nic-shell/blob/940907fc99fc8d73dbea0028b3a23095a660a42a/src/open_nic_shell.sv), one QDMA faces the host and the other faces Arm. D8S4 uses [three PCIe hard blocks](../../d8/dual_x8/phy/review.tcl#L228-L254). Both host endpoints advertised Gen4 x8 and negotiated Gen3 x8 on the test system. The Arm bridge implements a few register reads. Link training on that interface remains unverified.

<a id="d9-pf"></a>
### D9 Packet Fabric · Which link exposes PF1?

The offline configuration check found one PF0 on each Gen4 x8 host endpoint. Neither host endpoint has a management PF1. The FPGA instantiates a third QDMA facing the onboard LX2162A. That instance exposes PF0 and PF1 over a separate link configured for Gen3 x8. Negotiated speed and width on this link have yet to be measured.

The [D9 switch](../development/README_EN.md#d9-switch) selects one mode at a time. Host passthrough, per-port loopback, cross-port forwarding and Arm forwarding are mutually exclusive. Traffic cannot be split between the host and Arm concurrently.

A [separate mailbox prototype](../development/README_EN.md#d9-candidates) pairs a proposed host PF1 with Arm PF0. The mailbox and PF routing logic have been synthesized separately. Neither is part of SW9.

## One-Way Bandwidth Ceilings (After Line Coding Only)

Both PCIe Gen3 (`8 GT/s` per lane) and Gen4 (`16 GT/s` per lane) use `128b/130b` encoding. Multiplying `lane count × transfer rate × 128/130` gives the raw **one-way** payload ceiling after line coding (excluding the internal Arm link, and prior to TLP header overhead, DLLP link traffic, and QDMA descriptor/completion overhead):

| Host PCIe configuration | Per-link ceiling | One-way aggregate | Dual-100GbE simultaneous RX (~200 Gb/s C2H) |
|---|---:|---:|---|
| Factory Gen3 x16 | 126.0 Gb/s | 126.0 Gb/s | Both ports share one link; C2H saturates near ~126 Gb/s |
| Factory single Gen4 x8 | 126.0 Gb/s | 126.0 Gb/s | Half the slot sits unused; same single-link ceiling |
| D8 tested on Gen3 host (`2 × Gen3 x8`) | 63.0 Gb/s | 126.0 Gb/s | Dedicated link per port, but capped at ~63.0 Gb/s each |
| D8 design target (`2 × Gen4 x8`) | 126.0 Gb/s | 252.1 Gb/s | ~126.0 Gb/s per port, leaving headroom for PCIe overhead |

Transmitting on one optical port while receiving on the other splits traffic across opposite PCIe directions (H2C and C2H), hiding the one-way limit. **Simultaneous reception (or simultaneous transmission) on both 100GbE ports** stacks ~`200 Gb/s` onto the same PCIe direction. Note what bifurcation alone does and does not buy: **splitting a Gen3 x16 slot into two Gen3 x8 links leaves aggregate one-way bandwidth unchanged at `126.0 Gb/s`**. Reaching the `252.1 Gb/s` aggregate ceiling requires both links to negotiate **Gen4 x8**.

## BIOS Slot Bifurcation and Current Hardware Scope

Windows initially enumerated one device. After enabling `x8+x8` bifurcation for the slot in the BIOS and rebooting, both endpoints appeared.

While the [Vivado project checks](../../d8/results/project.txt) confirm that both FPGA endpoints advertise **Gen4 x8** capability, the [Windows link snapshot](../../d8/results/host-links.txt) reflects the Gen3 ceiling of the current test machine (PCI bus numbers vary across hosts and slots; match each PCIe device to `QSFP1` or `QSFP2` via the port-ID register in `BAR2`):

| Endpoint | Front-panel cage | Endpoint capability | Negotiated |
|---|---|---|---|
| 1 | QSFP1 | Gen4 x8 | Gen3 x8 |
| 0 | QSFP2 | Gen4 x8 | Gen3 x8 |

[D8S4 with KMDF 0.9.6.9](../development/README_EN.md#d8s4-clear-board) transferred 1,024 short frames over two rounds, draining and rebuilding both queues between rounds without a reboot.

- **The one-hour dual-100GbE run bypassed PCIe**: The [`D8` 11-billion-frame endurance test](../../d8/results/endurance_verified.txt) ran on a standalone carrier with host PCIe links and DMA disabled, using on-chip generators and checkers over an external OM4 loopback.
- **Dual Gen4 x8 negotiation and 200 Gb/s host DMA remain untested**: Qualifying full host bandwidth requires a **Gen4-capable host supporting `x8+x8` bifurcation**—verifying Gen4 x8 negotiation on both endpoints first, then measuring concurrent C2H DMA completions, host-memory byte rates, and drop counters across both ports simultaneously (see [`../development/README_EN.md`](../development/README_EN.md) for current KMDF progress).
