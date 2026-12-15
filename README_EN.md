# Alveo SN1000 FPGA firmware for dual 100GbE and dual PCIe x8

[中文](README.md) · [Build](#build-d8) · [Board bring-up](docs/bring-up/README_EN.md) · [Receiver plots](docs/development/eye2/receivers.png) · [Development log](docs/development/README_EN.md) · [Top-level RTL](d8/p9/src/open_nic_shell.sv) · [Test counters](d8/results/endurance_verified.txt)

The SN1000 has two 100G QSFP28 ports. Xilinx supported 100GbE on Port 1 only in [DS989 v1.4 (2022)](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2). This design runs **both ports at full line rate in both directions** on the `xcu26-vsva1365-2L-e`. The FPGA verified **11 billion frames in just over an hour**.

[![SN1000 dual 100GbE, two Gen4 x8 host endpoints tested at Gen3 x8 and a reserved Arm x8 link](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

- **Ethernet.** QSFP1 uses four GTY lanes and QSFP2 uses four GTM lanes. All eight lanes run at 25.78125 Gb/s NRZ. Each port has a dedicated CMAC clocked at 322.265625 MHz. Both ports connect directly to the FPGA datapath.
- **PCIe.** The [stock Gen3 x16 and single Gen4 x8 configurations](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) each top out at about 126 Gb/s per direction after line coding. To carry two 100G streams in the same direction, the design uses both PCIe blocks (`X0Y0` and `X0Y1`) with x8+x8 slot bifurcation. Each port gets a separate x8 link and QDMA instance with a 512-bit AXI-Stream interface at 250 MHz. Two Gen4 x8 links provide a theoretical 252 Gb/s per direction before transaction overhead. [PCIe topology](docs/pcie/README_EN.md)
- **Optical loopback.** A Corning OM4 MPO-12 cable connected two Finisar `FTLC9559REPM` SR4 modules on the same card. Both directions sustained line rate concurrently for at least **3,604.983 seconds**. Each receiver checked 5.5 billion frames. Both FCS error counters and all corrected and uncorrectable FEC codeword counters stayed at zero.

**Host testing so far covers dual Gen3 x8.** With x8+x8 bifurcation enabled in the BIOS, [Windows enumerated both endpoints](d8/results/host-links.txt) at the test platform's maximum link speed. Gen4 negotiation and 200 Gb/s host DMA throughput have yet to be measured.

**Onboard Arm.** A separate PCIe x8 link is reserved between the FPGA and the Arm processor, independent of the two host links. Arm development will start once both QSFP28 ports and the Windows driver are complete.

I developed this firmware with assistance from GPT-6.3 Astra. It uses code from [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) and [Taxi](https://github.com/fpganinja/taxi).

## Line-rate test

Each port transmitted a locally generated stream and checked the frames received from its peer. The FPGA handled generation and verification with host DMA disabled. Both modules were initialized before the run.

| 15 December 2026 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Wire rate | 99.999992 Gb/s | 99.999992 Gb/s |
| Frames sent | 5,500,000,000 | 5,500,000,000 |
| Frames verified at peer | 5,500,000,000 | 5,500,000,000 |
| Payload / FCS errors | 0 / 0 | 0 / 0 |
| Corrected / uncorrectable FEC codewords | 0 / 0 | 0 / 0 |

The wire-rate estimate counts 8,216 bytes per frame including Ethernet overhead for 8,192 bytes on AXI-Stream. [Counter dump](d8/results/endurance_verified.txt) · [Test dashboard](d8/results/endurance.png)

## Board bring-up

**Verify VCCINT at 0.85 V before loading the bitstream or starting traffic.** The same board has powered up at both 0.72 V and 0.85 V. Ten consecutive readings showed 0.721 V with the yellow DS12 LED already off.

The build used for the endurance test met timing at 0.85 V with just +0.023 ns WNS and +0.004 ns WHS. Check the 18 Critical CDC findings and the external reset, GPIO and UART timing assumptions before using a new build. The board controller firmware is unchanged. [Voltage measurements](docs/bring-up/README_EN.md)

**Link startup.** After a 30-second host shutdown with AC connected, the FPGA booted from Flash. Both PCIe endpoints responded to read-only BAR polling. The board controller reported both modules present and out of reset with LPMode high on both cages. Neither port achieved RX PCS lock or FEC alignment in 30 seconds. [Boot diagnostics](d8s1/#english)

The new startup sequencer checks each module, clears LPMode and reads the pins back. UART simulation and synthesis passed. Place and route is in progress. The next board test will compare PCS lock and FEC alignment before and after clearing LPMode. [Sequencer tests](d8s2/#english)

## Port mapping

| Endpoint | Front panel | PCIe block | Host datapath | Local queue |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |

Each endpoint advertises up to Gen4 x8. Both share slot PERST# and have FLR disabled. The host must support x8+x8 bifurcation to enumerate both. Control runs at 125 MHz. Each CMAC has its own nominal 322.265625 MHz clock.

The host path is configured for frames of 64–1518 bytes.

## Build D8

The reference environment uses Windows 11, Vivado 2026.2, Python 3.10+ and Git. Install device support for xcu26-vsva1365-2L-e and ensure the tool can generate the required IP, including QDMA 5.1 and CMAC UltraScale+ 3.1. Use a PowerShell session with Vivado and Python on PATH. No card is required.

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

Use a fresh, short ASCII output path without spaces. The script stages the build under D:/d8/p9. It fetches two files from a pinned upstream revision, checks the input hashes, creates the project and IP, synthesizes the design, runs placement and routing, checks the reports, and writes the lab bitstream and matching probes. A full run can take several hours.

To stop after IP generation and resume later, use the following commands in a separate output directory.

~~~powershell
python d8/build.py D:/d8test --until project
python d8/build.py D:/d8test --start synth
~~~

The ordered stages are prepare, project, synth, route and bit. Use --start and --until to select a range. To supply Vivado explicitly, pass --vivado followed by the path to vivado.bat. See [NOTICE](NOTICE.md) for offline inputs. For custom RTL, update the relevant [source digests](d8/p9/manifest.json) and review any affected interface and timing checks.

The project is under p9/build/au45n/open_nic_shell/. The final files are p9/r4/n6_4e364438_lab.bit and p9/r4/n6_4e364438_lab.ltx. Inspect timing.rpt, cdc_details.rpt and the build logs before considering hardware use. This workflow performs no programming or Flash writes.

I cloned the public repository, generated the Vivado project and ran the dual-endpoint simulation successfully. I haven't repeated the full synthesis, place-and-route and bitstream build from that clone. The endurance run used the original build.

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

Preserve the copyright and license notices in each file. See [NOTICE](NOTICE.md) for upstream revisions, modifications and per-file licensing. The two-layer adapter is distributed separately from the RTL. Only the fabrication files for that revision are included.
