# Alveo SN1000 · Dual 100GbE + Dual PCIe Gen4 x8 SmartNIC

## [中文说明 →](README.md)

[Build](#build-d8) · [Pin map](docs/board/README_EN.md) · [Board bring-up](docs/bring-up/README_EN.md) · [Receiver plots](docs/development/eye2/receivers.png) · [Development log](docs/development/README_EN.md) · [Top-level RTL](d8/p9/src/open_nic_shell.sv) · [Test counters](d8/results/endurance_verified.txt)

This project started with a straightforward goal: run an Alveo SN1000 as a dual-port 100GbE NIC under Windows. Xilinx's 2022 datasheet, [DS989 v1.4](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2), lists `2×100G QSFP28` under board hardware specifications while listing only `Port 1` for the supported 100GbE network configuration.

Before finishing a Windows driver, I qualified the optical paths on a standalone PCIe carrier with host DMA disabled, cabling `QSFP1` directly to `QSFP2` over a single OM4 patch cord and placing packet generators and frame-by-frame checkers inside the FPGA. **Both optical ports sustained 100 Gb/s full duplex simultaneously for over an hour—5.5 billion frames per direction, 11 billion frames verified in total, with zero FCS errors and zero corrected or uncorrectable RS-FEC codeword increments.**

**On the host side, one x16 edge connector is split into two independent PCIe Gen4 x8 endpoints**, giving each 100GbE port eight dedicated lanes and its own QDMA engine. With `x8+x8` slot bifurcation enabled in the test machine's BIOS, [both links currently negotiate Gen3 x8](d8/results/host-links.txt) (the limit of that host platform). Dual Gen4 x8 negotiation and sustained 200 Gb/s host-memory DMA throughput have not been tested yet.

[![SN1000 dual 100GbE, two Gen4 x8 host endpoints tested at Gen3 x8 and a reserved Arm x8 link](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

Back in the Windows host, both PCIe endpoints enumerated after slot bifurcation, but neither optical receiver locked. The modules had stayed powered across FPGA reloads on the bench. [D8S1 later showed both LPMode pins high](#booting-from-flash) after a host shutdown.

> **Measure `VCCINT` before loading D8 or running traffic.** This same card has powered up at both `0.72 V` and `0.85 V`—including ten consecutive `0.721 V` readings taken after the yellow `DS12` LED went out. `D8` was timed and hardware-tested exclusively at `0.85 V`. Hold off on loading this bitstream until `VCCINT` is confirmed steady at `0.85 V`. [Bring-up & rail measurements](docs/bring-up/README_EN.md)

## Hardware status at a glance

| Subsystem | Verified boundary on hardware |
|---|---|
| Dual 100GbE optics (`D8`) | Concurrent 100 Gb/s line rate in both directions over a single OM4 jumper on a standalone carrier (modules pre-initialized, host DMA off; 5.5B frames/direction). |
| Host PCIe split (`D8`–`D8S4`) | [Windows enumerated two independent Gen3 x8 endpoints](d8/results/host-links.txt) under `x8+x8` BIOS bifurcation. Dual Gen4 x8 negotiation awaits a Gen4-bifurcating host. |
| Module startup | D8S1 exposed the cage pins. D8S2 lowered both `LPMode` pins automatically but logged persistent QSFP2 CH1 errors after a cold boot. D8S3 saw no errors even before its RX restart. |
| Host DMA (D8S4) | [KMDF 0.9.6.9](docs/development/README_EN.md#d8s4-clear-board) passed two full-ring runs of 256 frames per direction (64 bytes each), including queue teardown and rebuild. Sustained throughput and NDIS networking remain untested. |
| Onboard Arm SoC | D9 targets Gen3 x8 on the separate FPGA-to-LX2162A link. Link training remains unverified. |

<a id="line-rate-test"></a>

## Two cages, two transceiver families, and an hour at line rate

On the `xcu26-vsva1365-2L-e`, the two front-panel cages wire into different transceiver architectures: `QSFP1` connects to four **GTY** lanes, while `QSFP2` connects to four **GTM** lanes. The [Taxi](https://github.com/fpganinja/taxi) `AU45N` example only enables `QSFP1`, and because GTM uses different transceiver primitives, reset sequencing, and calibration from GTY, cloning the `QSFP1` wrapper for the second port was not an option. Adapting the dual-CMAC layout from [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell), each port runs four `25.78125 Gb/s` NRZ lanes into its own `322.265625 MHz` CMAC with separate clock and reset trees.

On 15 December 2026, running on a standalone carrier with host DMA disabled, two pre-initialized Finisar `FTLC9559REPM` (100GBASE-SR4) modules were looped port-to-port on the same card through a Corning OM4 MPO-12 patch cord:

| 15 December 2026 · D8 R4 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Wire rate | 99.999992 Gb/s | 99.999992 Gb/s |
| Frames sent | 5,500,000,000 | 5,500,000,000 |
| Frames verified at peer | 5,500,000,000 | 5,500,000,000 |
| Payload / FCS errors | 0 / 0 | 0 / 0 |
| Corrected / uncorrectable FEC codewords | 0 / 0 | 0 / 0 |

Each test frame carries `8,192` bytes on AXI-Stream, corresponding to `8,216` bytes on the wire once preamble, FCS, and inter-frame gap are included. Each transmitter ran for `3,615.040 seconds`; aligning timestamps across all `725` sample sets in the [verified counter dump](d8/results/endurance_verified.txt) confirms at least **`3,604.983 seconds`** of simultaneous bidirectional full-rate load.

Extending an earlier half-hour run to a continuous hour required an RTL change rather than a longer Tcl sleep: the hardware generator stops as soon as it hits its preset frame target, and at `8,216` wire bytes per frame, an hour at 100 Gb/s takes nearly 5.5 billion frames—exceeding 32 bits (`4,294,967,295`). Both the master frame counters and the sequence number embedded in beat 0 of the [optical test engine](d8/p9/src/sn1000_optical_test.sv) were widened to **33 bits** so the peer checker would not see wrapped sequence IDs past `2³²` frames.

![D8 OM4 optical counters showing 5.5 billion frames per direction](d8/results/endurance.png)

## One x16 slot, two independent Gen4 x8 endpoints

The [factory host configurations](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) offer either PCIe Gen3 x16 or a single Gen4 x8 link. After 128b/130b line coding, either option tops out near `126 Gb/s` per direction before TLP overhead—enough for one 100GbE port, but short of the ~`200 Gb/s` needed when both ports receive into host memory at the same time.

Because a single Gen4 x8 link occupies only half of an x16 slot, the upper eight lanes sit free for the FPGA's second PCIe hard block. `D8` enables both `X0Y0` and `X0Y1`, pairing each optical port with a dedicated QDMA instance; if both links negotiate Gen4 x8, their combined post-encoding ceiling reaches roughly `252 Gb/s` per direction. [PCIe topology & bandwidth math](docs/pcie/README_EN.md)

On first boot in the PC, Windows saw only one device. Enabling `x8+x8` bifurcation for that slot in the BIOS brought up [both endpoints](d8/results/host-links.txt) on the next reboot. Watch the bracket labels when plugging fibers—logical `PORT 0` maps to front-panel `QSFP2`:

| Endpoint | Front panel | PCIe block | Host datapath | Local queue |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |

Each endpoint advertises Gen4 x8 with FLR disabled, shares physical slot `PERST#`, and runs its AXI-Lite control plane at `125 MHz`. The host datapath accepts `64–1518` byte frames, separate from the `8,192`-byte frames used by the standalone optical generator.

Between the FPGA and the onboard Arm processor, a dedicated internal `PCIe x8` interface remains reserved without consuming any of the 16 host slot lanes. In the [D9 configuration](docs/pcie/README_EN.md#d9-pf), only this internal interface exposes PF1. Each host endpoint exposes PF0 alone.

## Booting from flash

During the standalone bench test, board power stayed uninterrupted across FPGA reconfigurations after both modules had exited low-power mode. Back inside the host PC, both CMAC clocks ticked at ~`322.266 MHz`, yet across a [30-second capture](d8/results/host-optics.txt) neither receiver achieved RX PCS block lock or RS-FEC alignment.

To inspect cage pins without mutating state, [`D8S1`](d8s1/README_EN.md) added a read-only FPGA window to query the board management controller. After a ~30-second host shutdown with AC connected, `D8S1` booted automatically from flash and responded to `BAR` reads on both endpoints, while seven verified controller replies revealed both modules seated and out of reset with **`LPMode` driven high** on both cages.

[`D8S2`](d8s2/README_EN.md) added a 50 MHz startup sequencer to verify each module, clear `LPMode`, and read the pins back. On hardware, both cages returned `0x05` on their initial module ID query, succeeded on a single automatic retry each, and stepped GPIO from `0x9C` to `0x99` (`LPMode=0`). Behaviour then diverged depending on how the card was restarted:

- **In-place FPGA reload from flash (host running)**: Across separate `60-second` and `300-second` idle captures, both ports held continuous lock with zero RS-FEC corrections and zero symbol errors.
- **Full AC power cycle (cold boot)**: Both PCIe links negotiated Gen3 x8 and both optical ports locked, yet `QSFP1 → QSFP2` logged continuous RS-FEC corrections isolated to `QSFP2` RX `CH1`, with zero reverse-path errors and zero uncorrectable codewords on either port.

Across four ~1-minute idle captures on that single cold boot—with no test traffic, no resets, and untouched cabling—the fraction of received codewords corrected by FEC drifted down from **`48.84%`** to **`44.80%`, `31.61%`, and `22.06%`**, incrementing every second. Those percentages measure corrected codeword fractions, not bit error rate (BER). [Counter deltas & startup trace comparison](d8s2/README_EN.md)

Because the correction rate decayed on its own over time, a single post-reset reading could not isolate whether retraining helped. [`D8S3`](d8s3/README_EN.md) therefore issues one reset pulse to all four `QSFP2` GTM RX lanes on startup and captures 60-second idle snapshots immediately before the pulse and after relock. An [independent timing audit](docs/development/README_EN.md#d8s3) on the reopened `D8S3` checkpoint confirmed `19 ps` of setup slack and `1 ps` of hold slack.

After writing flash and rebooting the host (AC power removal was not independently confirmed), `D8S3` booted from flash with dual Gen3 x8 links—and **`QSFP2` logged zero corrections even in the 60-second baseline *before* the RX restart**. The 60-second post-relock window and a separate five-minute check on both ports were clean as well. Because the `CH1` symptom never reproduced on [that idle boot](docs/development/README_EN.md#d8s3-restart), retrain effectiveness against an active `CH1` fault remains unproven.

### Measure `VCCINT` even after `DS12` goes out

On one boot, waiting for the yellow `DS12` LED to extinguish and polling `VCCINT` ten times in a row still returned `0.721 V` on every read. The `D8` `R4` bitstream used for the one-hour test closed timing against the `0.85 V` (`-2L`) model with just `+0.023 ns` WNS and `+0.004 ns` WHS, alongside 18 Critical CDC paths to review and I/O timing assumptions on external reset, GPIO, and UART. The board management controller still runs its original factory firmware. [Voltage timeline & troubleshooting](docs/bring-up/README_EN.md)

[Read pre/post-retrain counters on your card](d8s3/README_EN.md#readback) · [Windows dual-BAR2 snapshots & BAR0 write/restore checks](docs/development/README_EN.md#bar2-s3)

## Build D8

The instructions below build the `D8` baseline (`P9` snapshot). For the `QSFP2` GTM RX restart experiment, use the [`D8S3` build flow](d8s3/README_EN.md#build-a-bitstream) instead.

The [`D8S4` C2H queue-drain overlay](d8s4/README_EN.md) packages dual-endpoint drain-marker RTL, driver-free XSim suites, and its own bitstream flow. Its lab build passed routing and timing sign-off and boots automatically from flash: `KMDF 0.9.4` first verified WDF buffer setup with [CPU-side frame copies](docs/development/README_EN.md#d8s4-kmdf), and `KMDF 0.9.5` transferred the [first live 64-byte hardware DMA frame each way](docs/development/README_EN.md#d8s4-first-dma) before halting on a pre-ACK `PORT0` context `W4` check.

In the [0.9.6.8 hardware run](docs/development/README_EN.md#d8s4-wrap-board), all 512 frames matched. Both CQ ACK counts reached 256 and both STOP checks passed. RX W1 stayed at `0x300` after the descriptor indices wrapped and credits reached zero. The driver retained both DMA buffers.

[KMDF 0.9.6.9](docs/development/README_EN.md#d8s4-clear-board) switched the RX software context command from `INV` to `CLEAR`. RX W1 returned to zero on both endpoints. The driver released the buffers and rebuilt both queues without a reboot. All 1,024 frames across two rounds matched.

**D9 is under development.** [Frame switch sources and offline build](d9/README_EN.md) keep both host links in direct mode by default. Reopening SW9 confirmed +0.013 ns WNS and +0.010 ns WHS. Three critical warnings, 20 critical CDC destinations and clock and I/O constraints need review. Sign-off and hardware tests are pending. [Development log](docs/development/README_EN.md#d9-switch)

The one-hour optical endurance test ran on the `R4` bitstream built from the original workspace. From a fresh clone of this public repository, Vivado project generation and dual-endpoint XSim simulation have been verified; a full end-to-end synthesis, place-and-route, and bitstream build has not yet been re-run from scratch out of the public clone.

The reference environment uses Windows 11, Vivado 2026.2, Python 3.10+, and Git. Install device support for `xcu26-vsva1365-2L-e` and ensure Vivado has valid licenses to generate `QDMA 5.1` and `CMAC UltraScale+ 3.1` bitstreams. Building and simulating require no card. Run the commands below in a PowerShell session with `python` and `vivado.bat` on `PATH`:

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

Pick a short, unused ASCII output directory with no spaces. The script stages `p9/` inside that directory without modifying the repository checkout; on first run, `prepare` fetches two unmodified files from a pinned upstream commit and verifies SHA-256 digests across all 100 inputs. See [`NOTICE.md`](NOTICE.md) for upstream URLs, air-gapped `--upstream` staging, and licensing.

| Stage | Actions | Primary outputs (relative to `D:/d8/p9`) |
|---|---|---|
| `prepare` | Fetch pinned upstream inputs, verify SHA-256 hashes and optical test interlock | `manifest.json` |
| `project` | Create Vivado project, generate and check IPs, pinout, and clocks | `build/au45n/open_nic_shell/open_nic_shell.xpr` |
| `synth` | Synthesize IPs and top level, check for unresolved black boxes | `synth_final.log`, `utilization.rpt` |
| `route` | Link netlist, place and route, audit post-route timing and CDC | `r4/routed.dcp`, `r4/timing.rpt`, `r4/cdc_details.rpt` |
| `bit` | Re-audit reports, export and verify lab bitstream and debug probes | `r4/n6_4e364438_lab.bit`, matching `.ltx` |

To verify your toolchain installation before committing to a multi-hour full build, stop after IP/project setup in a separate directory and resume from synthesis later (use `--until` / `--start` to select any stage range, or `--vivado` to pass `vivado.bat` explicitly):

~~~powershell
python d8/build.py D:/d8test --until project
python d8/build.py D:/d8test --start synth
~~~

If you modify any RTL or XDC file, update its digest in [`d8/p9/manifest.json`](d8/p9/manifest.json) and re-audit affected clocks, interfaces, and post-route reports (`timing.rpt`, `cdc_details.rpt`); on hash mismatches, check tool versions, line endings, and stage logs first. The build workflow never connects to hardware or writes flash.

## Check the counters and run the simulation

From the repository root, Python alone recalculates frame totals, error counts, and wire rate from the [`725` archived sample sets](d8/results/counters.txt). Evaluating against the nominal `322.265625 MHz` MAC clock yields `100.000000 Gb/s`, compared with `99.999992 Gb/s` in the [bench report](d8/results/endurance_verified.txt):

~~~powershell
python d8/results/verify.py
~~~

Once synthesis finishes, run the dual-endpoint XSim testbench against the locally generated IP netlists to verify endpoint startup/shutdown, single-endpoint restart, and 405 `BAR2` reads (with the QDMA hard IP represented by an interface model):

~~~powershell
python d8/sim/test.py D:/d8
~~~

## GTY eyes and GTM samples

Captured on 14 December 2026 over same-card OM4 loopback at `25.78125 Gb/s` NRZ per lane, with external links locked and packet generators idle (separate from the `D8` endurance run).

The upper four panels show 2D BER eye scans (`33 × 127` grid points per lane) on `QSFP1`'s GTY receivers. The lower four panels plot `1,750` post-equalization ADC level samples and amplitude histograms per lane on `QSFP2`'s GTM receivers; because the GTM horizontal axis indexes sample number rather than phase offset, those traces cannot be used to read eye opening width or BER.

[![EYE2 · Four GTY BER eye scans and four GTM amplitude distributions](docs/development/eye2/receivers.png)](docs/development/eye2/receivers.png)

<details>
<summary>Flash boot and earlier transceiver bring-up dashboards</summary>

![D8 progress after the Flash boot check](d8/results/progress.png)

</details>

## Development history

| Date | Milestone |
|---|---|
| 2026-11-15 | [Two-layer ADK2 SmartLynq adapter](hardware/adk2-2l/README_EN.md) · [Fabrication ZIP](hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip) · [BOM](hardware/adk2-2l/BOM.csv) — static checks only |
| 2026-12-13 | [Store-and-forward and optical testbenches](optics/README_EN.md), [offline Windows QDMA ABI tests](host/qdma_abi/README_EN.md) |
| 2026-12-14 | [C3 dual-PF implementation](c3/README_EN.md) — offline place-and-route only |
| 2026-12-15 | [D8 dual-endpoint baseline](d8/README_EN.md) — one-hour dual-100GbE run, separate flash boot and [smoke test](d8/results/smoke_verified.txt) |
| 2026-12-16 | Windows dual-endpoint enumeration; [D8S1](d8s1/README_EN.md) board-controller readback; [D8S2](d8s2/README_EN.md) module init; [D8S3](d8s3/README_EN.md) RX restart; [D8S4](d8s4/README_EN.md) C2H queue drain |

`P9` is the `D8` source snapshot and `R4` is the routed build used for the one-hour endurance test. Subsequent overlays track specific bring-up experiments: `D8S1` (`P10`) queries post-boot cage pins, `D8S2` (`P11`) automates `LPMode` initialization, `D8S3` (`P12`) brackets a single `QSFP2` GTM RX restart with paired 60-second idle captures, and `D8S4` (`P13`) adds per-endpoint C2H queue-drain markers.

[RTL](d8/p9/src/) · [Constraints](d8/p9/constr/au45n/) · [Project checks](d8/results/project.txt) · [Simulation](d8/results/simulation.txt) · [Routing and timing](d8/results/implementation.txt) · [Optical status after boot](d8/results/host-optics.txt)

## Licensing

A solo project with assistance from GPT-6.3 Astra. The FPGA design adapts modules from [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) and [Taxi](https://github.com/fpganinja/taxi).

Preserve all copyright and license headers in individual files. See [`NOTICE.md`](NOTICE.md) for pinned upstream revisions, modification summaries, and per-file licensing. Fabrication files for the two-layer SmartLynq adapter are distributed separately outside the software and RTL open-source licenses.
