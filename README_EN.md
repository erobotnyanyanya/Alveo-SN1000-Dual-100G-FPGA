# Alveo SN1000 FPGA firmware for dual 100GbE and two PCIe x8 endpoints

[中文](README.md) · [Build D8](#build-d8) · [Bring-up notes](docs/bring-up/#english) · [GTY eyes and GTM samples](docs/development/eye2/receivers.png) · [Development log](docs/development/#english) · [Top-level RTL](d8/p9/src/open_nic_shell.sv) · [Test counters](d8/results/endurance_verified.txt)

Xilinx listed two 100G ports on the SN1000 in [DS989 v1.4 (2022)](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2), but supported 100GbE on Port 1 only. With my own FPGA datapath, **both ports sustained 100GbE line rate for over an hour. All 11 billion frames passed verification.**

The two ports use different transceivers. **QSFP1 has four GTY lanes and QSFP2 has four GTM lanes**, all running at 25.78125 Gb/s NRZ. Each port has its own CMAC and PCIe x8 endpoint on the XCU26. Traffic bypasses the onboard Arm processor.

I built this project solo with help from GPT-6.3 Astra. It uses code from [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) and [Taxi](https://github.com/fpganinja/taxi).

## An hour at line rate

I didn't have a Windows NIC driver yet, so I put the packet generators and checkers in the FPGA. I fitted two Finisar `FTLC9559REPM` 100GBASE-SR4 modules and connected them with a Corning OM4 12-fiber MPO cable. Each port sent traffic while checking every frame from the other port. The modules were already initialized and host DMA was off.

| D8 · 15 December 2026 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Wire rate | 99.999992 Gb/s | 99.999992 Gb/s |
| Frames sent | 5,500,000,000 | 5,500,000,000 |
| Frames verified at peer | 5,500,000,000 | 5,500,000,000 |
| Payload / FCS errors | 0 / 0 | 0 / 0 |
| Corrected / uncorrectable FEC codewords | 0 / 0 | 0 / 0 |

The two runs overlapped at line rate for at least **3,604.983 seconds**. Each frame carried 8,192 AXI bytes. The wire-rate calculation counts 8,216 bytes including Ethernet overhead. [Counters](d8/results/endurance_verified.txt) · [Test dashboard](d8/results/endurance.png)

## One slot, two Gen4 x8 endpoints

[The stock options](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) were Gen3 x16 or a single Gen4 x8. Either gives about 126 Gb/s per direction after line coding. Two ports sending to the host need 200 Gb/s.

A Gen4 x8 endpoint leaves eight lanes free, so I used both PCIe blocks on the XCU26 and gave each port its own QDMA instance. With both links at Gen4 x8, the theoretical total is 252 Gb/s per direction before PCIe transaction overhead. [Wiring and bandwidth calculations](docs/pcie/)

Windows initially found just one device. Enabling `x8+x8` bifurcation in the BIOS brought up [both endpoints at Gen3 x8](d8/results/host-links.txt), the limit of this test machine. **Dual Gen4 x8 negotiation and 200 Gb/s host DMA remain untested.**

## Both ports lost lock after a shutdown

On 16 December I powered the host down for about 30 seconds with AC still connected. The FPGA booted from Flash and I could read BAR registers on both endpoints in Windows. [D8S1](d8s1/) showed both modules present and out of reset, with both LPMode pins high. Neither receiver achieved PCS lock or FEC alignment in the next 30 seconds.

[D8S2](d8s2/) checks each module at startup, drives LPMode low and reads it back. The UART simulation passed and Vivado is synthesizing the top level. The next board test will show whether the links come up.

## Check VCCINT before loading D8

I measured both 0.72 V and 0.85 V on the same board. Once, even after the yellow DS12 LED went out, I got ten consecutive readings of 0.721 V. **Check that VCCINT is stable at 0.85 V before loading D8 or running traffic.**

The R4 build used the 0.85 V model. WNS was just +0.023 ns and WHS was +0.004 ns. Review the 18 Critical CDC findings and the timing assumptions for external reset, GPIO and UART. I wrote up a possible [board controller recovery procedure](docs/bring-up/#english) but haven't flashed the controller.

## D8 port mapping

| Endpoint | Front panel | PCIe block | Host datapath | Local queue |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |

Each endpoint advertises up to Gen4 x8. Both share slot PERST# and have FLR disabled. The host must support x8+x8 bifurcation to enumerate both. Control runs at 125 MHz. Each CMAC has its own nominal 322.265625 MHz clock. Neither host path requires Arm software forwarding.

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

I cloned the public repository, generated the Vivado project and ran the dual-endpoint simulation successfully. I haven't repeated the full synthesis, place-and-route and bitstream build from that clone. The hour-long run used the original R4 build.

## Check the counters and run the simulation

From the repository root, use Python to recalculate frame totals, errors and wire rate from the [saved samples](d8/results/counters.txt). Using the nominal MAC clock gives 100.000000 Gb/s compared with 99.999992 Gb/s in the original record.

~~~powershell
python d8/results/verify.py
~~~

After synthesis, run XSim with the generated IP netlists to test startup, shutdown, single-endpoint restart and BAR2 reads. The simulation uses an interface model for the QDMA hard IP.

~~~powershell
python d8/sim/test.py D:/d8
~~~

## Development history

| Date | Milestone |
|---|---|
| 2026-11-15 | [Two-layer ADK2 adapter](hardware/adk2-2l/), static checks only |
| 2026-12-13 | [Store-and-forward and optical tests](optics/), [offline Windows QDMA tests](host/qdma_abi/) |
| 2026-12-14 | [C3 dual-PF implementation](c3/), offline only |
| 2026-12-15 | [D8](d8/) hour-long run, separate Flash boot and [smoke test](d8/results/smoke_verified.txt) |
| 2026-12-16 | Windows enumerated both endpoints. [D8S1](d8s1/) read board controller status. [D8S2](d8s2/) added module initialization. |

P9 is the D8 source snapshot and R4 is the build tested on hardware. [RTL](d8/p9/src/) · [Constraints](d8/p9/constr/au45n/) · [Project checks](d8/results/project.txt) · [Simulation](d8/results/simulation.txt) · [Routing and timing](d8/results/implementation.txt) · [Optical status after boot](d8/results/host-optics.txt)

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

## Licensing

Preserve the copyright and license notices in each file. See [NOTICE](NOTICE.md) for upstream revisions, modifications and per-file licensing. The two-layer adapter is distributed separately from the RTL. Only the fabrication files for that revision are included.
