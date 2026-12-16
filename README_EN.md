# Alveo SN1000 FPGA firmware for dual 100GbE and dual PCIe x8

[中文](README.md) · [Build](#build-d8) · [Board bring-up](docs/bring-up/README_EN.md) · [Receiver plots](docs/development/eye2/receivers.png) · [Development log](docs/development/README_EN.md) · [Top-level RTL](d8/p9/src/open_nic_shell.sv) · [Test counters](d8/results/endurance_verified.txt)

I wanted to use both 100G ports on an SN1000 under Windows. Xilinx listed two QSFP28 cages in [DS989 v1.4 (2022)](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2), but the only supported 100GbE configuration used Port 1.

With a custom bitstream on the `xcu26-vsva1365-2L-e`, **both ports sustained 100 Gb/s full duplex for over an hour**. The FPGA generated and checked all 11 billion frames. Host DMA was disabled for that run.

[![SN1000 dual 100GbE, two Gen4 x8 host endpoints tested at Gen3 x8 and a reserved Arm x8 link](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

## Hardware status

| Path | Tested on the card |
|---|---|
| QSFP28 | Both ports at line rate over a single OM4 cable, with the modules initialized before the run |
| Host PCIe | [Windows enumerated two Gen3 x8 links](d8/results/host-links.txt) with x8+x8 bifurcation enabled. Dual Gen4 x8 and 200 Gb/s host DMA remain untested. |
| Module startup | D8S2 deasserted LPMode on both modules after an FPGA reload. Both receivers locked in the 60 s and 300 s idle captures. A later cold boot succeeded but showed substantial FEC correction in one direction. |
| Onboard Arm | A separate x8 link is reserved for Arm. Work on that interface starts after dual-port bring-up and the Windows driver. |

> **Check VCCINT before loading D8.** This build was timed and tested at 0.85 V. The same card has also come up at 0.72 V. After the yellow DS12 LED went out, I took ten readings. All ten were 0.721 V. [Bring-up notes](docs/bring-up/README_EN.md)

## Datapath

The ports use different transceivers. QSFP1 runs on four GTY lanes and QSFP2 on four GTM lanes, all at 25.78125 Gb/s NRZ. Each port has its own reset sequence, 322.265625 MHz CMAC and QDMA instance.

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

Before the endurance test, I switched bitstreams without cycling power to the modules. They were already initialized by the time D8 started sending frames. The next test started with the host powered off.

I shut the host down for 30 seconds with AC still connected. On power-up, both endpoints responded to BAR reads. Both modules were present and out of reset, but their LPMode pins were high. Neither receiver achieved PCS lock or FEC alignment over the next 30 seconds. [Boot diagnostics](d8s1/#english)

The [new sequencer](d8s2/#english) checks each module, deasserts LPMode and reads the pins back. UART simulation and synthesis passed. Post-route timing shows 19 ps of setup slack, 4 ps of hold slack and zero minimum pulse-width slack. An independent check of the routed checkpoint reproduced those margins. The QDMA paths passed review. The programming files and rollback package passed offline checks. Before the update, D8S1 negotiated Gen3 x8 on both links and VCCINT measured 0.847–0.850 V.

The 40 MiB backup matched the verified D8S1 readback byte for byte. Vivado programmed and verified D8S2 in flash. An independent 40 MiB readback matched the expected SHA-256 digest. A single SmartLynq-triggered reload from flash brought up D8S2 while the host stayed running. Three consecutive reads returned `0x44385332`.

GPR2 recorded a GPIO transition from `0x9C` to `0x99` on both FTLC9559REPM modules. Both LPMode pins read low. The first ID read on each port returned `0x05`, then succeeded on retry. Each receiver showed lock in 61/61 samples over 60 seconds and 301/301 samples in a separate 300-second capture on the same FPGA boot. Neither port recorded any new corrected or uncorrectable FEC codewords or lane symbol errors. No test frames were sent. [Idle link counters](d8s2/#english)

After a subsequent full power cycle, Windows enumerated both endpoints on separate root ports at **Gen3 x8**. D8S2 booted automatically from flash with LPMode low on both ports. **Optical link quality failed on repeat testing.** Four separate idle captures after the same cold boot showed corrected codeword fractions of 48.84%, 44.80%, 31.61% and 22.06% at QSFP2 without a receiver restart. These figures are not BER. Corrections continued in every sampling interval. Errors remained concentrated on QSFP2 RX CH1. There were no corrections in the reverse direction and no uncorrectable codewords in either direction. All 71 startup requests matched across the two boots. The cause of the CH1 errors remains open. [Counters and startup timing](d8s2/#english)

[D8S3 build scripts, RTL and XSim tests](d8s3/README_EN.md) cover a single QSFP2 RX restart between two 60-second idle captures. Top-level synthesis passed. Post-route timing and board measurements are pending.

## Build D8

For the QSFP2 RX restart experiment, use the [D8S3 build](d8s3/README_EN.md#build-a-bitstream) instead.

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
| 2026-12-13 | [Store-and-forward and optical tests](optics/), [offline Windows QDMA tests](host/qdma_abi/) |
| 2026-12-14 | [C3 dual-PF implementation](c3/), offline only |
| 2026-12-15 | [D8](d8/) hour-long run, separate Flash boot and [smoke test](d8/results/smoke_verified.txt) |
| 2026-12-16 | Windows enumerated both endpoints. [D8S1](d8s1/) read board controller status. [D8S2](d8s2/#english) added module initialization. |

P9 is the D8 source snapshot and R4 is the build tested on hardware. D8S1 (P10) adds diagnostics and D8S2 (P11) adds automatic module initialization.

[RTL](d8/p9/src/) · [Constraints](d8/p9/constr/au45n/) · [Project checks](d8/results/project.txt) · [Simulation](d8/results/simulation.txt) · [Routing and timing](d8/results/implementation.txt) · [Optical status after boot](d8/results/host-optics.txt)

## Licensing

I developed this firmware with help from GPT-6.3 Astra. The design uses code from [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) and [Taxi](https://github.com/fpganinja/taxi).

Preserve the copyright and license notices in each file. See [NOTICE](NOTICE.md) for upstream revisions, modifications and per-file licensing. The two-layer adapter is distributed separately from the RTL. Only the fabrication files for that revision are included.
