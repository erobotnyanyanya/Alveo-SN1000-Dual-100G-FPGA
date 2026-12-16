# D8 / P9 R4 · Dual PCIe x8 Endpoint Baseline

**[中文说明 →](README.md)** · [Project home](../README_EN.md) · [Build D8](../README_EN.md#build-d8) · [PCIe topology](../docs/pcie/README_EN.md) · [Board bring-up](../docs/bring-up/README_EN.md) · [Development log](../docs/development/README_EN.md) · [Follow-up: D8S1](../d8s1/README_EN.md)

D8 pairs each 100GbE port on the SN1000 with a separate PCIe x8 endpoint. See [Build D8](../README_EN.md#build-d8) for prerequisites and commands.

[**P9**](p9/) is the source snapshot. **R4** is the routed build used for the one-hour test (`USERID=0x4E364438`). R5 gained 5 ps of hold slack at the cost of 19 ps of setup slack. I took R4 to the bench with 23 ps of setup slack left.

D8S1 through D8S4 added board diagnostics, module initialization, a QSFP2 RX restart experiment and C2H queue drain logic. The host DMA results belong to [D8S4](../d8s4/README_EN.md). In the D8 endurance run, the FPGA generated and checked every frame.

## Source Entry Points and Rebuild Scope

Invoking [`build.py`](build.py) stages a clean `p9/` workspace under a short ASCII output directory, leaving the repository tree untouched and never accessing hardware or flash. The build uses the following inputs and locally generated IP.

1. **Two external upstream files**: [`p9/`](p9/) ships 98 of the 100 inputs listed in [`p9/manifest.json`](p9/manifest.json). The remaining two unmodified files (`cms_subsystem.sv` and `qdma_subsystem_c2h_ecc.tcl`) are omitted from this repository and fetched automatically from the pinned upstream commit during `prepare`. For air-gapped machines, pass `--upstream` pointing to a pre-fetched checkout as shown in [`../NOTICE.md`](../NOTICE.md).
2. **Vivado-generated IP**: Both host QDMA 5.1 cores (`d8_host0`, `d8_host1`), the reserved Arm-side QDMA core, both CMAC UltraScale+ 3.1 cores, SysMon, AXI CDC bridges, crossbars, and C2H ECC blocks are generated locally during `project` and `synth` using Vivado 2026.2 with `xcu26-vsva1365-2L-e` device support and valid IP licenses. No prebuilt IP netlists are distributed here.
3. **Rebuild status** — A fresh checkout passed [Vivado project generation](results/project.txt) and the [dual-endpoint XSim tests](sim/test.py) ([results](results/simulation.txt)). The [archived](results/) timing and hardware measurements came from the original R4 build. The [offline checks](results/implementation.txt) passed on those original artifacts. A full rebuild from the public tree through synthesis, routing, bitstream generation and a repeat hardware run is still pending.

At the top level, [`open_nic_shell.sv`](p9/src/open_nic_shell.sv) splits the 16 host edge-connector lanes into two `x8` slices and wires each slice to its own endpoint and CMAC subsystem. Within [`p9/src/utility/`](p9/src/utility/), four modules handle the per-port host path:

| Module | Role |
|---|---|
| [`d8_endpoint`](p9/src/utility/d8_endpoint.sv) | Per-port host endpoint and control plane. Integrates QDMA, C2H, and the packet adapter, exposes a private 16 MiB `BAR2` window (two-step startup via `ARM` and `GO`, a separate `STOP` command, read-only CMAC status mapping, 64–1518 B frame-length checks, and in-flight RX accounting), and blocks host MMIO writes to the optical control plane. |
| [`d8_qdma`](p9/src/utility/d8_qdma.sv) | QDMA IP wrapper and local clock/reset bridge. Instantiates `d8_host0` or `d8_host1` by port index, derives the local 125 MHz AXI-Lite clock via a `BUFGCE_DIV` divide-by-two off the 250 MHz stream clock, and gates AXI-Lite CDC and AXIS handshakes across reset release so stale skid beats cannot leak into the IP. |
| [`d8_c2h`](p9/src/utility/d8_c2h.sv) | Single-queue card-to-host (C2H) datapath. Strips multi-queue round-robin arbitration down to a single local `PF0` / `QID 0` stream, computes 512-bit payload CRC32 and control ECC, and queues `{qid, pkt_id, size}` in a 43-bit synchronous FIFO to format 8-byte completions. |
| [`d8_path_epoch`](p9/src/utility/d8_path_epoch.sv) | Per-link epoch gating and TX drain accounting. Sequences reset release and quiet intervals across the 250 MHz AXIS and 322.265625 MHz CMAC clock domains, comparing accepted TX frames against CMAC-emitted frames over a 12-bit Gray-coded crossing to report when the transmit pipe is empty. |

The top level, endpoint, QDMA wrapper and C2H path adapt [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell). [Taxi](https://github.com/fpganinja/taxi) supplies synchronization modules and timing scripts. The [optical test engine](p9/src/sn1000_optical_test.sv) uses CERN-OHL-S-2.0. See [NOTICE](../NOTICE.md) for revisions, licenses and exceptions.

## Port Mapping, Timing Margins, and Pre-Flight Rail Check

On the `XCU26`, the two QSFP28 cages use different transceiver families and map in reverse order between logical port numbers and front-panel bracket labels:

| Logical port | Bracket label | Transceivers & line rate | CMAC clock | PCIe block & lanes | Host datapath & local queue |
|---|---|---|---|---|---|
| `PORT 0` | `QSFP2` | 4 × GTM @ 25.78125 Gb/s NRZ | 322.265625 MHz | `PCIE4CE4_X0Y1` · Slot `[7:0]` | `PF0` · `QID 0` · 512-bit AXIS @ 250 MHz |
| `PORT 1` | `QSFP1` | 4 × GTY @ 25.78125 Gb/s NRZ | 322.265625 MHz | `PCIE4CE4_X0Y0` · Slot `[15:8]` | `PF0` · `QID 0` · 512-bit AXIS @ 250 MHz |
| Onboard Arm (reserved) | Internal board link | — | — | `PCIE4CE4_X0Y2` · Internal `[23:16]` | Dedicated refclk & reset; software not started |

Each host endpoint advertises **PCIe Gen4 x8** with FLR disabled and shares physical slot `PERST#` (see [`../docs/pcie/README_EN.md`](../docs/pcie/README_EN.md) for lane allocation and bandwidth ceilings). The internal `x8` link to the onboard Arm SoC ([`d8_arm.sv`](p9/src/d8_arm.sv)) uses none of the 16 host slot lanes. Whenever either host PCIe link comes up or enables its datapath lease, a hardware interlock disables the onboard optical packet generator.

> **Verify `VCCINT` at `0.85 V` before loading D8 or running traffic.** `R4` (`510,629` routed nets; [`results/implementation.txt`](results/implementation.txt)) was timed and tested exclusively at the `0.85 V` (`-2L`) operating point, closing with **+0.023 ns** WNS, **+0.004 ns** WHS, **0.000 ns** WPWS, and **18 Critical CDC** paths across reset and internal CMAC crossings still flagged for manual review. This same card has powered up at `0.72 V` even after the yellow `DS12` LED extinguished—see [`../docs/bring-up/README_EN.md`](../docs/bring-up/README_EN.md) before applying load.

## 15 December 2026 · Standalone OM4 Loopback Endurance Run

To qualify both 100GbE optical paths at full duplex before a Windows NIC driver existed, I ran the card on a standalone carrier with host PCIe links and host DMA disabled, connecting two pre-initialized Finisar `FTLC9559REPM` (100GBASE-SR4) transceivers on the same board through a Corning OM4 12-fiber MPO patch cord. Each test frame carries `8,192` bytes on AXI-Stream, corresponding to `8,216` bytes on the wire once preamble, FCS, and inter-frame gap are included.

Each transmitter ran for `3,615.040` seconds toward a 5.5-billion-frame target (using 33-bit frame counters and sequence numbers packed into the first beat). Because JTAG polls the two ports sequentially, subtracting two live counters mid-run would mistake polling skew for packet loss; instead, `725` timestamped sample sets established at least **`3,604.983` seconds** of concurrent bidirectional line-rate traffic, and final totals were reconciled after both generators stopped and drained:

| Direction | Frames sent | Verified at peer | FCS errors | Estimated wire rate |
|---|---:|---:|---:|---:|
| QSFP1 → QSFP2 | 5,500,000,000 | 5,500,000,000 | 0 | 100.00 Gb/s |
| QSFP2 → QSFP1 | 5,500,000,000 | 5,500,000,000 | 0 | 100.00 Gb/s |

Across the run, `VCCINT` held at `0.847–0.853 V`, and payload errors, FCS errors, per-lane symbol error deltas, and corrected or uncorrectable RS-FEC codeword deltas all remained **`0`** ([`results/endurance_verified.txt`](results/endurance_verified.txt), dashboard capture [`results/endurance.png`](results/endurance.png)). You can audit all [`725` archived sample sets](results/counters.txt) from the repository root using Python's standard library alone:

~~~sh
python -B d8/results/verify.py
~~~

[`results/verify.py`](results/verify.py) evaluates wire rate at `100.000000 Gb/s` using the nominal `322.265625 MHz` MAC clock, compared with `99.999992 Gb/s` in the archived bench summary. After synthesis generates the IP netlists, running `python d8/sim/test.py D:/d8` from the repository root exercises dual-endpoint start/stop, single-endpoint restart, and 405 simulated `BAR2` reads (including torn-snapshot rejection) against a QDMA interface stub.

The one-hour run above executed *before* programming configuration flash, and board power had stayed uninterrupted across bitstream loads after the optical modules were initialized. After writing `R4` to FPGA configuration flash, flash boot and a separate smoke test with 16,384 frames per direction ([`results/smoke_verified.txt`](results/smoke_verified.txt)) were verified independently.

## 16 December 2026 · Windows Host Enumeration and No PCS Lock

Moving the card—with `D8` in flash—back into a Windows host initially exposed only a single PCIe device. Enabling `x8+x8` slot bifurcation in the motherboard BIOS brought up two independent endpoints, both negotiating **Gen3 x8** (the limit of that test platform, while advertising Gen4 x8 capability. See [`results/host-links.txt`](results/host-links.txt)) and responding cleanly to read-only `BAR2` polling. Actual Gen4 x8 negotiation, host-memory DMA throughput, and Windows network-stack integration remain untested on the D8 baseline.

Neither optical link came up on that host boot, however. Over a [`30.006`-second optical observation window](results/host-optics.txt) (31 samples per port), both CMAC clocks ticked near `322.266 MHz`, yet PCS block lock, FEC alignment, and received codeword counts stayed at `0` on both ports while VIO logged periodic RX reset activity roughly every `750 ms`.

Because the bitstream was identical to the one-hour bench run, the difference pointed to power-up and module initialization state after a cold host start—something D8's host registers alone could not observe. Inspecting the cage control signals through the board management controller became the task of the follow-up diagnostic overlay, **[`D8S1 / P10`](../d8s1/README_EN.md)**.
