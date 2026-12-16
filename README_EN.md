# FPGA Design for the Alveo SN1000 SmartNIC

## [中文说明 →](README.md) · Dual&nbsp;100GbE + Dual&nbsp;PCIe&nbsp;Gen4&nbsp;x8

[Build](#build-d8) · [Board bring-up](docs/bring-up/README_EN.md) · [Receiver plots](docs/development/eye2/receivers.png) · [Development log](docs/development/README_EN.md) · [Top-level RTL](d8/p9/src/open_nic_shell.sv) · [Test counters](d8/results/endurance_verified.txt)

Xilinx listed two 100G QSFP28 cages on the Alveo SN1000 in [DS989 v1.4 (2022)](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2), but the only supported 100GbE configuration used Port 1. The goal here is to use both ports under Windows.

The first test needed no driver. On a standalone carrier, a single OM4 cable connected QSFP1 to QSFP2. With the modules already initialized and host DMA disabled, the custom FPGA design generated numbered frames at both ends and checked each frame at the other end. **Both ports sustained 100 Gb/s full duplex for over an hour.** All 5.5 billion frames in each direction passed. Neither receiver logged an FCS error or a corrected or uncorrectable FEC codeword.

**One x16 slot, two independent Gen4 x8 endpoints.** Each port has its own QDMA engine and eight PCIe lanes. With the slot split x8+x8, both links negotiated Gen3 x8 on the test host. Dual Gen4 x8 and 200 Gb/s host DMA remain untested.

[![SN1000 dual 100GbE, two Gen4 x8 host endpoints tested at Gen3 x8 and a reserved Arm x8 link](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

Back in the host, Windows found both PCIe endpoints but neither receiver locked. The modules had stayed powered through the bitstream change on the bench. After a fresh power-up, both `LPMode` pins were high.

## Hardware status

| Path | Tested on the card |
|---|---|
| QSFP28 | Both ports at line rate over a single OM4 cable, with the modules initialized before the run |
| Host PCIe | [Windows enumerated both endpoints at Gen3 x8](d8/results/host-links.txt) on separate root ports. |
| Module startup | D8S3 booted from flash on restart and cleared LPMode on both modules. Neither receiver logged a correction during the five-minute idle check. AC removal was not confirmed. |
| Onboard Arm | A separate x8 link is reserved for Arm. Work on that interface starts after dual-port bring-up and the Windows driver. |

> **Check VCCINT before loading D8.** This build was timed and tested at 0.85 V. The same card has also come up at 0.72 V. After the yellow DS12 LED went out, I took ten readings. All ten were 0.721 V. [Bring-up notes](docs/bring-up/README_EN.md)

## Datapath

On the `xcu26-vsva1365-2L-e`, QSFP1 connects to four GTY lanes and QSFP2 to four GTM lanes. Both run 25.78125 Gb/s NRZ per lane, but the two transceiver families have different calibration and reset sequences. Each port has its own clocks, reset logic, 322.265625 MHz CMAC and QDMA instance.

The [stock host configurations](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) give you about 126 Gb/s per direction with either Gen3 x16 or a single Gen4 x8 link. That's enough for one 100G port. To receive on both at once, D8 uses both PCIe blocks in the FPGA. At Gen4 x8 per endpoint, the two links provide a theoretical 252 Gb/s in each direction before transaction overhead. [PCIe topology and lane assignments](docs/pcie/README_EN.md)

| Endpoint | Front panel | PCIe block | Host datapath | Local queue |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |

Enable x8+x8 bifurcation on the host slot. Each endpoint advertises Gen4 x8. Both share the slot's `PERST#` signal and have FLR disabled. The control interface runs at 125 MHz. The host datapath accepts 64–1518 byte frames.

## Line-rate test

I used a pair of Finisar `FTLC9559REPM` 100GBASE-SR4 modules and a Corning OM4 MPO-12 cable to connect QSFP1 directly to QSFP2 on the same card. Each port sent numbered frames and checked the stream from the other port. After both transmitters stopped and the pipelines drained, I compared each TX count with the number of frames verified at the far end.

| 15 December 2026 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Wire rate | 99.999992 Gb/s | 99.999992 Gb/s |
| Frames sent | 5,500,000,000 | 5,500,000,000 |
| Frames verified at peer | 5,500,000,000 | 5,500,000,000 |
| Payload / FCS errors | 0 / 0 | 0 / 0 |
| Corrected / uncorrectable FEC codewords | 0 / 0 | 0 / 0 |

The two transmitters ran concurrently at line rate for at least **3,604.983 seconds**. Each frame occupied 8,192 bytes on the optical test engine’s AXI-Stream interface. The rate calculation includes the preamble, FCS and interpacket gap, for a total of 8,216 bytes on the wire. [Counter dump](d8/results/endurance_verified.txt) · [Test dashboard](d8/results/endurance.png)

## Booting from flash

After a 30-second shutdown with AC still connected, both endpoints responded to BAR reads. The [D8S1 diagnostics](d8s1/README_EN.md) showed both modules present and out of reset, with both `LPMode` pins high.

[D8S2](d8s2/README_EN.md) reads each module ID, clears LPMode and checks the pins again. Both modules returned `0x05` on the first ID query and succeeded on the next try. Both GPIO readings changed from `0x9C` to `0x99`. What happened next depended on how the board came up.

* **FPGA reload with the host running.** Both receivers held lock through separate 60-second and 300-second idle captures. No FEC or symbol error counters advanced.
* **Full power cycle.** Both receivers still held lock, but QSFP2 corrected codewords every second. All symbol errors were on RX CH1. The reverse direction stayed clean and neither port reported uncorrectable codewords.

Four one-minute samples on that same cold boot put the corrected fraction at **48.84%, 44.80%, 31.61% and 22.06%** of received codewords. No test frames were sent. The percentages measure how often FEC intervened. They do not give a bit error rate. [Startup timing and counter deltas](d8s2/README_EN.md)

The rate fell on its own with no reset or cable change. To test what an RX restart actually buys, [D8S3](d8s3/README_EN.md) takes a 60-second idle capture on either side of a single reset request to all four QSFP2 RX lanes. An [independent timing check](docs/development/README_EN.md#d8s3) on the reopened checkpoint confirmed 19 ps of setup slack and just 1 ps of hold slack.

After the host restarted, D8S3 loaded from flash and both PCIe links came up at Gen3 x8. **QSFP2 recorded zero corrections even before the RX restart.** The next 60 seconds were clean too, as was a separate five-minute check on both ports. [These idle measurements](docs/development/README_EN.md#d8s3-restart) did not reproduce the CH1 fault, so they cannot tell us whether retraining clears it.

[Read the before/after counters on your own card](d8s3/README_EN.md#readback) · [Windows BAR2 reads and BAR0 write tests](docs/development/README_EN.md#bar2-s3)

## Build D8

For the QSFP2 RX restart experiment, use the [D8S3 build](d8s3/README_EN.md#build-a-bitstream) instead.

[D8S4 queue drain tests](d8s4/README_EN.md) include the RTL for both endpoints, XSim testbenches and a bitstream build. With KMDF 0.9.5, [hardware DMA transferred one 64-byte frame each way](docs/development/README_EN.md#d8s4-first-dma). Both payloads matched, but a PORT0 context check failed before ACK.

[KMDF 0.9.6.5](docs/development/README_EN.md#d8s4-prefetch-board) verified 255 frames of 64 bytes in each direction over two Gen3 x8 links. Both endpoints passed CQ ACK and STOP. Disabling low-latency prefetch aligned the fetch counts, but RX W1 still read `0x300`. DMA buffers on both endpoints remain allocated pending drain verification. Sustained throughput is untested.

I used Windows 11, Vivado 2026.2, Python 3.10+ and Git. Install device support for `xcu26-vsva1365-2L-e`, including QDMA 5.1 and CMAC UltraScale+ 3.1. Run the commands below in PowerShell with Vivado and Python on `PATH`. No card is required.

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

Choose a short, unused output path with no spaces or non-ASCII characters. The script fetches two files from a pinned upstream revision and verifies the input hashes. A full build can take several hours.

To check the toolchain first, stop after IP generation. The second command resumes the same build at synthesis.

~~~powershell
python d8/build.py D:/d8test --until project
python d8/build.py D:/d8test --start synth
~~~

The ordered stages are prepare, project, synth, route and bit. Use --start and --until to select a range. To supply Vivado explicitly, pass --vivado followed by the path to vivado.bat. See [NOTICE](NOTICE.md) for offline inputs. For custom RTL, update the relevant [source digests](d8/p9/manifest.json) and review any affected interface and timing checks.

For a build in `D:/d8`, open the Vivado project in `p9/build/au45n/open_nic_shell/`. The bitstream and probes are `p9/r4/n6_4e364438_lab.bit` and `p9/r4/n6_4e364438_lab.ltx`. Check `timing.rpt`, `cdc_details.rpt` and the build logs before loading the design. The script leaves the FPGA and flash untouched.

I verified project generation and dual-endpoint simulation from a fresh clone. I haven't rebuilt the bitstream from that clone. The results above come from the original R4 build.

R4 met timing at 0.85 V with just +0.023 ns WNS and +0.004 ns WHS. Review the 18 Critical CDC findings and the timing assumptions for external reset, GPIO and UART on each build. The board controller firmware is unchanged. [Voltage measurements](docs/bring-up/README_EN.md)

## Check the counters and run the simulation

From the repository root, use Python to recalculate frame totals, errors and wire rate from the [saved samples](d8/results/counters.txt). Using the nominal MAC clock gives 100.000000 Gb/s compared with 99.999992 Gb/s in the original record.

~~~powershell
python d8/results/verify.py
~~~

After synthesis, run XSim with the generated IP netlists to test startup, shutdown, single-endpoint restart and BAR2 reads. The simulation uses an interface model for the QDMA hard IP.

~~~powershell
python d8/sim/test.py D:/d8
~~~

## GTY eyes and GTM samples

14 December 2026 · OM4 · 25.78125 Gb/s NRZ per lane

The upper panels show four GTY receiver eye scans on QSFP1. The lower panels show four GTM post-equalization sample traces and histograms on QSFP2. GTM samples are indexed by sample number and cannot establish eye width or BER. The links were up with the generator idle, separate from the D8 endurance run.

[![EYE2 · Four GTY BER eye scans and four GTM amplitude distributions](docs/development/eye2/receivers.png)](docs/development/eye2/receivers.png)

## Test dashboards

These screenshots come from the saved dashboards for the standalone OM4 test on 15 December 2026, before the Windows host test.

![D8 OM4 optical counters showing 5.5 billion frames per direction](d8/results/endurance.png)

<details>
<summary>Bring-up milestones and earlier transceiver tests</summary>

![D8 progress after the Flash boot check](d8/results/progress.png)

</details>

## Development history

| Date | Milestone |
|---|---|
| 2026-11-15 | [Two-layer ADK2 adapter](hardware/adk2-2l/README_EN.md) · [Fabrication ZIP](hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip) · [BOM](hardware/adk2-2l/BOM.csv), static checks only |
| 2026-12-13 | [Store-and-forward and optical tests](optics/README_EN.md), [offline Windows QDMA tests](host/qdma_abi/README_EN.md) |
| 2026-12-14 | [C3 dual-PF implementation](c3/README_EN.md), offline only |
| 2026-12-15 | [D8](d8/README_EN.md) hour-long run, separate Flash boot and [smoke test](d8/results/smoke_verified.txt) |
| 2026-12-16 | Windows enumerated both endpoints. [D8S1](d8s1/README_EN.md) read board controller status. [D8S2](d8s2/README_EN.md) added module initialization. |

P9 is the D8 source snapshot and R4 is the build tested on hardware. D8S1 (P10) adds diagnostics and D8S2 (P11) adds automatic module initialization.

[RTL](d8/p9/src/) · [Constraints](d8/p9/constr/au45n/) · [Project checks](d8/results/project.txt) · [Simulation](d8/results/simulation.txt) · [Routing and timing](d8/results/implementation.txt) · [Optical status after boot](d8/results/host-optics.txt)

## Licensing

I developed this design with help from GPT-6.3 Astra and used code from [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) and [Taxi](https://github.com/fpganinja/taxi).

Preserve the copyright and license notices in each file. See [NOTICE](NOTICE.md) for upstream revisions, modifications and per-file licensing. The two-layer adapter is distributed separately from the RTL. Only the fabrication files for that revision are included.
