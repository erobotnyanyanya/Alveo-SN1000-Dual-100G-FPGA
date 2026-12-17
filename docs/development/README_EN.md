# SN1000 development log

[中文](README.md) · [Project home](../../README_EN.md) · [Board bring-up](../bring-up/README_EN.md) · [PCIe topology](../pcie/README_EN.md) · [Test records](../../d8/results/)

On 15 December 2026, both ports on this SN1000 sustained 100 Gb/s simultaneously for over an hour on a standalone carrier. All 11 billion frames passed verification. The next day, with the same bitstream running in a Windows host, both PCIe endpoints came up but neither optical receiver locked.

One detail stood out when I retraced the bench setup. The card had stayed powered between bitstream loads. Both modules were already initialized by the time the endurance run started.

## 10 November · Testing both ports without a driver

On page 1 of [Xilinx DS989 v1.4, 22 April 2022](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=1), Xilinx lists two QSFP28 cages on the card but specifies 100GbE only on Port 1. [Table 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) lists 2×100G interfaces for both SN1022 variants, as does the [board specification](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html).

Dual-port builds and screenshots were easy to find. Few reports gave the RTL revision, cable setup, overlap between full-rate runs and verified frame counts at both ends. I connected the two ports on the same card with a single patch cord and put a sequence number in every frame. Once traffic drained, I could compare each transmitter’s count with the number of frames verified at the opposite receiver.

The goal was a dual-port 100GbE NIC for Windows. A host RX count of zero would tell me very little on day one. The link might be down, the FPGA might have dropped a frame, or the driver might never have posted a descriptor.

I put the generators and checkers in the FPGA so I could test the optics independently. The plan for Windows was to start with read-only BAR access, follow a single frame from descriptor submission to completion, then move on to sustained traffic.

## November · Separate GTY and GTM paths

The card is an SN1022 in the SN1000 family. The reference designs also use names like U45N and `au45n`, so I checked pin assignments and primitive instances. The Taxi AU45N example enables only QSFP1, wired to four GTY lanes. QSFP2 uses four GTM lanes. Bringing up the second port meant changing the primitives, reset sequence and calibration flow.

I adapted the dual-CMAC structure from OpenNIC Shell and kept the clocks and reset trees separate for each port. All eight lanes run at 25.78125 Gb/s NRZ, feeding two independent CMAC instances clocked at 322.265625 MHz each.

The first [store-and-forward path](../../optics/rtl/sn1000_forward_path.sv) buffers a whole frame before forwarding it. That costs memory and adds latency, but it lets the receiver discard the entire frame even if the error flag arrives on the last beat.

The [testbench](../../optics/tb/tb_forward.sv) covers backpressure, errors on the final beat and resets halfway through a frame. In the saturation test, it blocks the output and sends 80 frames of 1,500 bytes each. The checks cover whole-frame drops when the buffer fills and recovery once the output can drain.

The bidirectional test uses 60, 64, 65, 100, 1,514 and 9,214-byte frames. On a 512-bit bus, a 64-byte frame fits in one beat. A 65-byte frame needs a second beat for just one byte. The later D8 host path is configured for 64–1518 bytes.

On 15 November I prepared fabrication files for a [two-layer SmartLynq adapter](../../hardware/adk2-2l/README_EN.md). That revision has only had static geometry and connectivity checks. On 24 November a direct connection attempt stalled during the JTAG scan. The test bitstream never loaded, so there are no frame measurements for that attempt.

## 12–13 December · VCCINT changed between boots

Windows enumerated the card on 12 December even though SysMon reported about 0.72 V on VCCINT. Removing and restoring AC power left the rail at 0.72 V. The next day I saw both voltage levels on the standalone carrier. All 501 valid controller replies in one capture reported 720 mV, in agreement with SysMon. After one card restart the rail was back at 0.85 V. The trigger is still unknown, so I [check VCCINT before running traffic](../bring-up/README_EN.md).

## 13 December · 2,048 good frames and two million symbol errors

OPT2 passed internal PMA loopback but failed to achieve block lock over OM4. I checked module management, `LPMode` and RS-FEC settings, then blinked the two LEDs at different rates to check the port mapping. Logical port 0 is QSFP2 and port 1 is QSFP1. The optical tests below use the front-panel labels.

Reseating the MPO connector at `QSFP1` during `OPT4` brought up the external loopback in both directions, yet the FEC corrected-codeword counter on `QSFP2` kept climbing. Adding per-lane symbol error counters in `OPT5` isolated the errors to receive channel `CH2` on `QSFP2`. The table below shows counter deltas from two measurement windows.

| Window | CH2 symbol errors | Corrected codewords | New uncorrectable codewords |
|---|---:|---:|---:|
| Idle, 30.006 s | 1,988,864 | 1,979,485 | 0 |
| Eight short bursts including idle gaps, 30.245 s | 2,003,244 | 1,993,713 | 0 |

In the second window, **all 2,048 frames in each direction passed payload verification**. Neither MAC recorded an FCS error. RS-FEC corrects errors before the MAC sees the frames. Checking just payloads and FCS would have missed two million symbol errors on one lane in half a minute.

The errors showed up on QSFP2 RX CH2. The module I eventually replaced was **the transmitter at the other end, in QSFP1**.

Electrical loopback in each cage failed to reproduce the persistent errors. Changing the OM4 cable and reseating the modules helped, but QSFP2 still logged about 30,148 corrected codewords per second at idle just before the swap. With the new module in QSFP1, the count stopped climbing even as reported RX power fell from 905 µW to 758 µW.

I missed one useful check. I never put the original module back in QSFP1 to see if the errors returned. The improvement could have come from the replacement or simply from reseating the connection.

## 13 December · The generator ran out of counter bits

Later that night, `OPT6` transmitted 2.75 billion frames in each direction over 1,807.520 seconds. Across 364 polling samples, symbol errors, corrected and uncorrectable FEC codewords, FCS errors, and payload mismatches showed no increase.

The generator stops at its target frame count. Doubling the Tcl wait would have added half an hour of idle samples. Running twice would have left a gap while the pipelines drained and the generator restarted.

An 8,192-byte AXI-Stream frame takes 8,216 byte times on the wire including the preamble, FCS and interframe gap. An hour at 100 Gb/s takes more frames than a 32-bit counter can hold.

~~~text
100,000,000,000 × 3,600 / (8,216 × 8) ≈ 5,477,117,819 frames / direction
32-bit unsigned counter maximum         = 4,294,967,295
~~~

`OPT7` widened both the master frame counters and the packet sequence number to 33 bits, packing the 33rd sequence bit into the first beat of every frame so the checker would not see wrapped sequence numbers past 2³² frames. D8 carries forward this [generator and checker](../../d8/p9/src/sn1000_optical_test.sv) with a target of 5.5 billion frames per direction.

The [one-hour capture](../../d8/results/counters.txt) shows the effect of the remaining 32-bit MAC counter. Both ports had the same initial and final readings.

| Counter | First sample `i=0` | Last sample `i=724` |
|---|---:|---:|
| `RATE.good` (33 bits) | 0 | 5,500,000,000 |
| `FEC5.good` (32 bits) | 16,384 | 1,205,049,088 |

The MAC count started at 16,384. Subtracting that baseline gives 1,205,032,704. Adding one wrap brings the total to `1,205,032,704 + 4,294,967,296 = 5,500,000,000` frames.

## 14 December · Receiver measurements at idle

With the OM4 link locked in both directions and the generators idle, I captured all eight receive lanes. The upper panels show BER eye scans for the four GTY lanes on QSFP1, each with a 33 × 127 grid of phase and voltage offsets. The lower panels show 1,750 post-equalization ADC samples per GTM lane on QSFP2 and their amplitude distributions. The horizontal axis of each trace is the sample index. These traces cannot give eye width or BER. The full-rate frame test followed the next day.

[![EYE2 GTY eye scans above the GTM samples](eye2/receivers.png)](eye2/receivers.png)

## 14 December · From two PFs to two x8 endpoints

The first three revisions dealt with reset timing. `C1` drove the CMAC reset synchronizer directly from combinational logic. `C2` registered that signal in the 125 MHz domain. In `C3`, the CMAC came out of reset first. Eight clocks later, reset release for the wrapper went through a four-stage synchronizer. A second cross-domain reset moved from a single-cycle pulse to an explicit [request-and-acknowledge handshake](../../c3/n6_arm_reset.sv), separating "the source domain issued a reset" from "the destination domain observed it." `C3` stopped at offline implementation and was never loaded onto the card.

### Two physical functions shared one link

My initial host architecture exposed two physical functions on a single QDMA instance over one PCIe Gen3 x16 link. At 8 GT/s per lane with 128b/130b encoding, one direction tops out at 8 × 16 × 128/130 ≈ 126 Gb/s before TLP header and DMA overhead. Transmitting on one port while receiving on the other splits load across opposite PCIe directions, hiding the bottleneck. Receiving 100 Gb/s on both optical ports at once pushes roughly 200 Gb/s in the same C2H direction, which a single Gen3 x16 link cannot carry.

The stock card also supports a single-link Gen4 x8 mode. It hits the same one-way ceiling as Gen3 x16, but it occupies only half of the x16 edge connector—leaving eight lanes free for a second PCIe hard block. The [D8 dual Gen4 x8 design](../pcie/README_EN.md) wires each optical port to its own hard block and 512-bit, 250 MHz QDMA interface. Logical `PORT 0` (`QSFP2` on the bracket) connects to `X0Y1`, while logical `PORT 1` (`QSFP1`) connects to `X0Y0`. A separate internal PCIe x8 link to the onboard Arm SoC stays reserved at the top level without using any of the 16 host slot lanes. Work on the Arm side will follow dual-port bring-up and the Windows driver.

`C4` formalized port ownership, queue assignment, and start/stop sequencing so a `STOP` command waits for admitted in-flight packets to drain. D8 then split the two ports into independent [host endpoints](../../d8/p9/src/utility/d8_endpoint.sv), each exposing its own local `PF0`, `QID 0`, and private clock domain while sharing the physical slot `PERST#`. With `x8+x8` slot bifurcation enabled in the motherboard BIOS, both endpoints negotiate independently up to a target of Gen4 x8 (about 126 Gb/s each, or 252 Gb/s combined after line coding). On a host that negotiates Gen3 x8, each link drops to about 63 Gb/s, so bifurcation alone adds no aggregate bandwidth without Gen4 link speed.

Software can now start, monitor, and stop each port independently, though a slot-level `PERST#` still resets both sides together. The [dual-endpoint testbench](../../d8/sim/tb.sv) covers queue stop, single-endpoint restart, stream backpressure, and malformed frame lengths, along with 405 simulated BAR2 reads—some deliberately straddling counter updates to verify that the [replay script](../../d8/sim/replay.py) rejects torn snapshots. The testbench models the QDMA interface. No data moved to or from host memory in this test.

## 15 December · Route selection and the one-hour test

I ran two implementation passes on the `P9` source snapshot. `R5` gained 5 ps of hold margin but left only 4 ps of setup slack, so I picked `R4` for hardware testing—trading those 5 ps of hold slack for an extra 19 ps of setup margin.

| Route | WNS | WHS |
|---|---:|---:|
| R4 | +0.023 ns | +0.004 ns |
| R5 | +0.004 ns | +0.009 ns |

I audited all 388 `TIMING-16` warnings in D8 against their startpoints, endpoints, and clocks without relaxing constraints. The [implementation report](../../d8/results/implementation.txt) still flags 18 critical CDC items for manual sign-off.

For the standalone bench run, I populated both cages with already-initialized Finisar `FTLC9559REPM` modules linked by a single Corning OM4 12-fiber MPO patch cord, keeping the host DMA paths disabled. Each transmitter ran for 3,615.040 seconds. Because JTAG polls the two ports sequentially, subtracting two live reads mid-run would mistake polling skew for packet loss. The 725 timestamped samples established at least **3,604.983 seconds** of concurrent full-rate load in both directions, and final counts were reconciled only after both transmitters halted and the pipelines drained. All 5.5 billion frames per direction verified cleanly with zero symbol errors, zero corrected or uncorrectable FEC codewords, zero FCS errors, and zero payload mismatches.

That [one-hour endurance record](../../d8/results/endurance_verified.txt) was captured before writing configuration flash. After programming flash, I ran an independent readback check, a boot test, and a separate [16,384-frame smoke test](../../d8/results/smoke_verified.txt) in each direction. Cumulative symbol counts from early transceiver bring-up, windowed deltas from the one-hour Ethernet run, and post-flash smoke counts belong to distinct test sessions and are tracked separately.

## 16 December · Both endpoints enumerated with the optical links down

Installed in the Windows host, the card initially showed up as a single PCIe device. Enabling `x8+x8` bifurcation for that slot in the BIOS brought up [both endpoints at Gen3 x8](../../d8/results/host-links.txt) (dual Gen4 x8 negotiation still awaits a Gen4 bifurcation host), and BAR polling worked on each device. Yet across a [30-second optical capture](../../d8/results/host-optics.txt), both CMAC clocks ran at about 322.266 MHz. Neither receiver achieved PCS block lock or FEC alignment. Both codeword counters stayed at zero.

On the bench carrier the day before, both transceivers had already been commanded out of low-power mode prior to the run, and board power never dropped while switching bitstreams. Cold-starting inside the host removed that pre-initialized state, showing that active MAC clocks, `DONE` high, and clean PCIe enumeration say nothing about optical readiness. Reading the cage control pins from the board controller became the immediate next step.

## 16 December · Reading LPMode through the board controller

To inspect cage state without losing host visibility, `D8S1` kept both PCIe endpoints intact and added a read-only FPGA window to query the board management controller. After writing FPGA configuration flash and verifying an independent 40 MiB readback byte for byte, I shut the host down for roughly 30 seconds with AC power still connected and booted back into Windows. JTAG read back `USERCODE` `0x44385331`, confirming automatic flash boot of the diagnostic image. Both links again negotiated Gen3 x8, and Windows Device Manager reported Code 0 on both read-only BAR diagnostic devices.

[Seven controller replies](../../d8s1/README_EN.md) narrowed the search. Both cages returned `0x9C` on each GPIO read and `0x07` for CMS. Both modules were present, power was enabled and reset was inactive. But both `LPMode` pins were high. In all 31 samples over 30.009 seconds, PCS block lock stayed at `0/20` on each port. Neither receiver reached FEC alignment or counted a single codeword.

A module can override its low-power input. D8S1 changed the UART handshake with the controller, and the capture included neither the override bits in byte 93 nor measurements of power draw or optical output. The next experiment was to drive `LPMode` low and compare receiver status before and after that change within a single boot.

## 16 December · D8S2 startup sequencer from simulation to flash

Both `LPMode` pins read high on D8S1. The [D8S2 sequencer](../../d8s2/README_EN.md) runs at 50 MHz and sends a fixed sequence of requests to the board controller. It checks each module, clears `LPMode` and reads the GPIOs back. The FPGA issues the writes internally. The host diagnostic window remains read-only.

I wanted to check the pins first, then look for RX PCS block lock and FEC alignment at idle. Checking frame delivery would take a separate traffic test.

### Retrying a read is straightforward. Retrying a write is risky.

If an acknowledgement goes missing, the controller may already have applied the masked write. The sequencer never repeats that write automatically. Before attempting a rollback it checks both cages and the local pins again.

The UART testbench replayed replies captured on the card, with 434 clocks per bit at 50 MHz. Only the delays between operations were shortened. The first I²C read on the first cage failed and succeeded on retry. Initialization took 70 exchanges (2,328 bytes), including four masked writes. Both simulated GPIO values went from `0x9C` to `0x99`.

The same RTL passed 23 message-level tests covering lost acknowledgements, a refusal on the second cage and a warm start with the modules already in normal power mode. In that last case the sequencer skipped the redundant writes.

### Top-level synthesis at 06:25 JST

Both host QDMAs and both CMACs were present in the synthesized netlist. Vivado estimated 734 LUTs and 525 flip-flops for the sequencer. The three constraint warnings carried over from D8S1. Two concerned property overrides and one pointed to a constraint file for a converter no longer instantiated. I kept all three on the list for implementation review.

### Incremental placement and routing

After linking the design, checking the physical mapping and running `opt_design`, I used the routed D8S1 checkpoint as the incremental reference. The new diagnostic window ran at 50 MHz. All clock targets stayed the same.

| Implementation stage | Metric type | WNS | TNS | WHS | THS | Min pulse-width slack | Min bus-skew slack |
|---|---|---:|---:|---:|---:|---:|---:|
| Post-placement | Estimated interconnect | +0.014 ns | — | — | — | — | — |
| First-pass router | Router stage estimate | +0.019 ns | 0 ns | +0.004 ns | 0 ns | — | — |
| Final routed report | Post-route STA | +0.019 ns | 0 ns | +0.004 ns | 0 ns | 0.000 ns | +1.066 ns |

Vivado routed all 508,948 nets without errors. The router's 19 ps setup and 4 ps hold estimates held up in STA. Minimum pulse-width slack came in at **0.000 ns**. DRC reported no errors or critical warnings. The 18 critical CDC source/destination pairs and three `TIMING-7` clock pairs matched D8S1 and remain open for review.

### Reopening the checkpoint after warning 35-4475

Incremental routing flagged a global clock routing guide (`35-4475`) and failed to replay one TX optimization. I reopened `routed.dcp` and checked every net with caching disabled.

| Independent audit | Finding |
|---|---|
| Net routing coverage | `ROUTED_FULLY=1`, `ERRORS_IN_ROUTES=0` |
| Clock definitions and periods | All 70 clocks matched the original timing report |
| Global clock trees | All 10,546 `GLOBAL_CLOCK` entries reported `ROUTED` |
| Independent STA and DRC | Reproduced all four slack margins above. Zero DRC errors or critical warnings |
| Unreplayed TX optimization | Audited all 2,323 affected registers individually. Worst setup and hold slacks were both positive |

I accepted the route and kept the warning in the build record. The QDMA review covered three groups of 121, 138 and 112 paths. All 371 passed when checked against the original start pins, end pins and clocks. Minimum setup slack for that subset was **+0.191 ns**. The design-wide WNS was **+0.019 ns**. Both host endpoints were configured for Gen4 x8.

### Preserving the tail of the last flash sector

Pre-bitstream DRC reported no errors. Vivado generated the `SPIx4` bitstream and debug probes before `write_bitstream` exited. The `.bit`, `.ltx`, `.mcs` and rollback package passed offline checks.

The D8S2 payload ends partway through an erase sector. I built the programming image from just the whole sectors needed to hold it, filling the unused end of the last sector with the original D8S1 bytes. Only the FPGA configuration flash was updated. The board controller kept its existing firmware.

## 16 December · Programming D8S2 and reloading the FPGA with Windows running

### Checking the first 40 MiB before and after programming

JTAG still identified D8S1. Both PCIe links were up at Gen3 x8, both drivers were running and Windows had logged no WHEA events since boot. `VCCINT` measured 0.847–0.850 V.

Through a temporary SPI bridge I read the first 40 MiB of flash and compared it byte for byte with the previous D8S1 readback. It matched, as did separate reads of the first 4 KiB and the last sector targeted for programming.

Vivado finished `Program/Verify` in 11 minutes 35 seconds. An independent 40 MiB readback matched the expected SHA-256 digest. All **4,810,684 bytes** after the payload within that range matched the original backup, including the unused tail of the last sector. The host stayed up with no new WHEA or bugcheck events.

### One more read on hardware than in simulation

I used SmartLynq to reload the FPGA once from flash without restarting Windows. Three consecutive reads returned `DONE=1`, `EOS=1` and `USERCODE=0x44385332` (D8S2). `VCCINT` stayed at 0.847–0.850 V. Automatic boot and PCIe re-enumeration would have to wait for a full power cycle.

The `GPR2` trace contained **71 requests**. The extra one was an ID read on the second cage. Only the first cage needed a retry in simulation. On hardware both initial reads returned `0x05`, and both succeeded on the next try. The sequencer still issued exactly four masked writes.

GPIO readback changed from `0x9C` to `0x99` on both cages fitted with Finisar `FTLC9559REPM` modules. Power was enabled, reset was inactive and both `ModSelL` and `LPMode` read low.

### Two separate idle captures

D8S1 had counted no codewords in 30 seconds with both MAC clocks running. On D8S2 both receivers were locked by the first sample. The second capture started after a gap, with no reset or parameter change. The startup record was byte-for-byte identical on both reads.

| Idle capture window | Port | Locked samples | FEC codeword delta | Corrected / uncorrectable delta | Per-lane symbol error delta |
|---|---|---:|---:|---:|---:|
| Window 1 · 60 s | QSFP2 | 61/61 | 1,172,046,628 | 0 / 0 | 0 on all four |
| Window 1 · 60 s | QSFP1 | 61/61 | 1,171,888,046 | 0 / 0 | 0 on all four |
| Window 2 · 300 s | QSFP2 | 301/301 | 5,859,591,389 | 0 / 0 | 0 on all four |
| Window 2 · 300 s | QSFP1 | 301/301 | 5,859,454,483 | 0 / 0 | 0 on all four |

Both 32-bit counters crossed zero twice in the five-minute capture. They were already running when sampling began. A single unsigned 32-bit subtraction across the window would lose 2³² codewords per port. Instead, I took each one-second difference modulo 2³² and summed all 300 intervals.

Both PCIe links reported up on all eight checks in the first capture and all 32 in the second. During the latter, `VCCINT` measured 0.847–0.850 V and die temperature ranged from 49.6 to 57.0 °C. The host stayed up without new WHEA events through JTAG disconnect.

Neither capture sent test frames. The [one-hour line-rate run](../../d8/results/endurance_verified.txt) used D8. D8S2 throughput was still untested.

## 16 December · Full power cycle, PCIe re-enumeration, and automatic D8S2 boot

The 60-second and 300-second idle captures were clean after a JTAG-triggered FPGA reload with the host powered. This time I removed power from the entire system before booting it again.

On startup, Windows enumerated two `10EE:9048` devices under separate PCIe root ports. Both advertised Gen4 x8 capability and negotiated **Gen3 x8**, and version `0.8.0.0` of the read-only diagnostic driver reported OK (problem code `0`) on each endpoint. System logs recorded an unexpected shutdown entry (`BugcheckCode=0`). There were no corresponding WHEA or BugCheck events.

No manual FPGA reload was issued on this boot. SmartLynq read back `USERCODE=0x44385332`, `DONE=1`, `EOS=1`, and `BOOT_STATUS=1`, confirming that `D8S2` configured itself automatically from flash. In the `GPR2` trace, the board controller opened with an unsolicited 19-byte `0x41` startup message. On the first module ID read for each cage, the controller returned `0x05`, and one automatic retry per port retrieved the full identification payload. Cage GPIO readings stepped from `0x9C` to `0x99` on both ports with `LPMode=0`.

### First idle capture after the cold boot · 60.004 seconds

Both ports reported lock on all 61 samples over 60.004 seconds. Yet the RS-FEC corrected-codeword counter on QSFP2 advanced in every one of the 60 one-second intervals.

| Counter delta | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Corrected codewords | 572,434,040 | 0 |
| Uncorrectable codewords | 0 | 0 |
| Symbol errors | 680,616,022 | 0 |

Out of `1,171,990,227` codewords received at `QSFP2`, **48.84% required FEC correction**. This fraction counts codewords and cannot be interpreted as BER. There were no test frames from which to measure packet loss.

Every one of the `680,616,022` symbol errors landed on `FEC lane 0`. With the lane mapping steady at `0xD8` and `D8S2`'s physical pinout, `FEC lane 0` maps to **`QSFP2` RX `CH1`**—a different lane from `QSFP2` `CH2`, where the earlier `OPT5` errors had appeared.

### Four idle captures across the same cold boot

I left the fiber and modules in place and took four complete idle captures, including the first one above, without resetting or reprogramming the card. There were gaps between windows. I discarded one interrupted capture.

| Window | Corrected / total codewords | Fraction corrected | Uncorrectable | CH1 symbol errors |
|---|---:|---:|---:|---:|
| 60.004 s | 572,434,040 / 1,171,990,227 | 48.84% | 0 | 680,616,022 |
| 60.002 s | 525,074,643 / 1,171,950,911 | 44.80% | 0 | 610,315,278 |
| 60.016 s | 370,478,084 / 1,172,185,805 | 31.61% | 0 | Not reported |
| 60.013 s | 258,633,904 / 1,172,164,470 | 22.06% | 0 | 270,866,768 |

Both receivers remained locked throughout the first three captures—logging `61/61` locked samples per port in each of the first two—and symbol errors in the third window stayed confined to `QSFP2` RX `CH1`. Roughly 30 minutes into the boot, with zero intervention, the corrected-codeword fraction in the fourth window had drifted down to **22.06%**, with all `270,866,768` symbol errors still isolated to `QSFP2` RX `CH1` and zero new errors on the remaining three lanes. Across all four captures, uncorrectable codeword deltas stayed at `0` in both directions, and the reverse path (`QSFP2 → QSFP1`) logged `0` corrected codewords.

Even as the fraction declined over half an hour, the corrected-codeword counter incremented in all 60 one-second intervals of every capture, ruling out a static burst left over from initial lock.

During the first two windows, `VCCINT` measured `0.847–0.850 V` (no `0.72 V` readings) while die temperature sat between `55.2` and `57.9 °C`, and a second check in Windows confirmed both links were still at Gen3 x8 with zero WHEA events. **Automatic flash boot, dual-endpoint PCIe enumeration, and `LPMode` deassertion all passed, whereas `QSFP1 → QSFP2` optical link quality failed.** Because no test traffic ran and no parts were swapped, these numbers alone cannot separate a transmitter fault from the patch cord or the GTM receiver.

### Comparing the 71 board-controller exchanges across both boots

To see whether the startup state machine behaved differently on a cold power-up versus an in-place FPGA reload, I diffed the two `GPR2` UART traces captured on the host. All 71 requests transmitted by the FPGA matched byte for byte. Setting aside the controller's unsolicited startup message at the head of the log, 67 of the 71 replies were also byte-identical. The remaining four differed only in module temperature and voltage telemetry.

Unwrapping the `GPR2` timestamp counter with the known inter-command delays—taking the first FPGA command as `t = 0`—gave the following times for the requests to clear `LPMode`.

| D8S2 startup mode | QSFP2 | QSFP1 |
|---|---:|---:|
| FPGA reload with host running | 8.285 s | 19.642 s |
| Full power cycle | 8.286 s | 19.650 s |

Relative to the first command, the `LPMode` writes differed by only `1 ms` on `QSFP2` and `8 ms` on `QSFP1`. What the trace cannot show is how long board rails and optical modules had already been powered before `t = 0`, or whether each transceiver's optics were actually ready when the request arrived.

D8S2 releases CMAC reset without waiting for both modules to be ready. As long as the receiver stays aligned, high FEC correction counts alone do not trigger a retrain. The modules also started at different temperatures. Separate tests are needed to isolate the effects of power sequencing, GTM receiver adaptation and initial module temperature.

The original [D8 endurance run](../../d8/results/endurance_verified.txt) on the standalone carrier verified 5.5 billion frames per direction with zero corrected or uncorrectable FEC codewords, but it ran a different bitstream on a different carrier under active traffic and cannot isolate what happened during these `D8S2` cold-boot idle captures.

The next experiment was to restart only the QSFP2 receiver once both modules were ready. D8S2 had no external trigger for that reset. More importantly, the fraction of corrected codewords had already fallen from 48.84% to 22.06% without any intervention. To tell whether a retrain made a difference, the next build would need to capture counts immediately before and after the reset on the same boot.

<a id="d8s3"></a>

## D8S3 · One RX reset request on QSFP2

Because the corrected-codeword fraction on `D8S2` had drifted from `48.84%` down to `22.06%` on its own without restarting the receiver, a low error count after an isolated reset would not by itself prove that retraining fixed anything. `D8S3` therefore brackets a single RX restart with two 60-second idle windows **within the same boot**, so both measurements come from the same receiver under the same power-up conditions.

`D8S3` carries over the two independent Gen4 x8 QDMA instances, both CMACs, the board-controller startup command table, and the VIO probe layout unchanged. Although the `D8S2` symbol errors landed strictly on `CH1`, the datapath reset pulse restarts all four GTM RX lanes on `QSFP2` together. The controller asserts the request at most once per boot without resetting PCIe or the TX datapath, though the link partner may briefly observe a remote fault while `QSFP2` relocks.

| Phase | Conditions and action | Observations |
|---|---|---|
| Baseline | Wait for both cages to pass the controller checks and both ports to hold lock for 2 s. Observe 60 s at idle. | Save snapshots A and B at the start and end. |
| Restart | With DMA and self-test idle, assert the RX restart request once for 16 cycles at 125 MHz. | Check for the RX reset response and reacquisition of lock. |
| After restart | Wait for 2 s of stable lock, then observe another 60 s at idle. | Save snapshots C and D at the start and end. |

All four snapshots are latched separately on chip so software compares `B − A` against `D − C`. Subtracting across the restart boundary (`D − A` or `C − B`) would mix counter epochs: if an RX reset zeroes a live MAC counter, a cross-reset subtraction could mistake that counter clear for a drop in errors.

### Simulation, synthesis, and the post-synth `open_run` crash

After offline source hash verification and all 88 physical pin checks passed, XSim cleared 13 receiver-control scenarios and replayed the 70 board-controller UART transactions. For the public [D8S3 overlay and testbenches](../../d8s3/README_EN.md), a synthetic UART peer replaces private board captures—deliberately failing the first module ID read, succeeding on retry, and asserting readiness only after both cages pass—and all three XSim suites (RX controller, AXI readback, and UART) passed.

Top-level `synth_design` finished with zero errors and zero critical warnings. Diffing the `.xci` files against `D8S2` (`P11`) confirmed zero changes across all `841` parameters per QDMA core (still configured for Gen4 x8 at 16 GT/s) and all `85` parameters per CMAC. Because the 32-bit codeword counters had wrapped twice during `D8S2`'s five-minute capture, I also drove the actual `D8S3` RTL across a `2³²` counter rollover in simulation, passing the four snapshots through the clock-domain handshake and reading the 48-word AXI window twice under read-channel backpressure before verifying the decoded deltas in Python.

Right after saving the synthesis checkpoint, Vivado hit an access violation inside `open_run` while loading IP constraints back into the synthesis process. After verifying the saved checkpoint digest, I launched a fresh Vivado process and linked the same netlist with `link_design`. Both host QDMAs and both CMACs were intact, and only logical port 0 (`QSFP2`) instantiated the new RX snapshot logic. The [public build](../../d8s3/README_EN.md#build-a-bitstream) now splits synthesis and `link_design` across two processes in the same way.

### Incremental route, 1 ps hold slack, and independent timing checks

On the lab machine, incremental implementation reused roughly `99.4%` of cell placements from the routed `D8S2` checkpoint with unchanged top-level ports (the public flow places from scratch without a reference DCP). Placement estimated WNS at **+0.019 ns** and emitted notices on two reference clock trees during incremental reuse.

Vivado routed all `511,410` routable nets with zero routing errors. Initial post-route STA matched the placement setup estimate, while hold slack came in much tighter at **1 ps**:

| Check | Worst slack | Total negative slack |
| --- | ---: | ---: |
| Setup | WNS +0.019 ns | TNS 0 ns |
| Hold | WHS +0.001 ns | THS 0 ns |

Tracing the routed netlist confirmed two independent Gen4 x8 PCIe blocks (`8` GTY lanes each) and verified that the new reset pulse fans out strictly to its own register feedback and the RX reset synchronizer on logical port 0 (`QSFP2`). External datapath reset inputs on both transmitters and on `QSFP1` RX remain tied to constant `0`, with no direct connection to PCIe. Worst slack across the `247` cross-clock snapshot paths was `+2.287 ns`, and the CDC report listed the exact same 18 critical destinations as `D8S2`.

To resolve the two incremental clock-tree notices, I reopened `routed.dcp` in a separate Vivado process: STA reproduced `WNS +0.019 ns` and `WHS +0.001 ns` (`TNS = 0`, `THS = 0`), all `10,555` clock nets reported `ROUTED`, and both CMACs passed min/max delay checks at the inputs and outputs of their RX and TX paths. All `371` `TIMING-16` paths matched the standalone timing report, leaving the following minimum slacks across the three QDMA groups:

| QDMA | Minimum slack |
| --- | ---: |
| Host 0 | +0.356 ns |
| Host 1 | +0.310 ns |
| Onboard | +0.191 ns |

### Programming configuration flash and checking the first 40 MiB

The exported `.bit`, `.ltx`, and `SPI x4` `.mcs` files passed packaging and standalone verification, with the configuration payload extracted from `.mcs` matching `.bit` byte for byte. Using the archived `40 MiB` `D8S2` flash dump, I assembled both the `D8S3` candidate image and a `D8S2` recovery image locally and verified each through the tail of its final sector. Pre-upgrade checks on the running `D8S2` card confirmed dual Gen3 x8 links up and idle across three consecutive polls, matching startup trace records, and `VCCINT` at `0.847–0.850 V`. A fresh `40 MiB` flash backup—plus spot-reads of the first `4 KiB` and the last target sector—matched the `D8S2` archive byte for byte.

Vivado erased, programmed, and verified `567` sectors (`64 KiB` each) in the FPGA boot region over `SPI x4` in 11 minutes 35 seconds. An independent `40 MiB` readback matched the `D8S3` payload across the first `37,129,784` bytes and matched the pre-update backup across the remaining `4,813,256` bytes, including the unused tail of the final rewritten sector. The host stayed up with zero new WHEA events or bug checks, and I closed JTAG without forcing an FPGA reload.

<a id="d8s3-restart"></a>

### D8S3 boots from flash and CH1 stays quiet before the reset

On the subsequent host restart—where AC power removal was not independently confirmed and no JTAG reload was issued—two consecutive reads returned `DONE=1`, `EOS=1`, `BOOT_STATUS=1`, and `USERCODE=0x44385333`. Windows enumerated both endpoints at Gen3 x8 with healthy read-only diagnostic drivers, and the sequencer cleared `LPMode` on both cages.

The on-chip controller reached `phase=10` after issuing its single `QSFP2` RX restart pulse, observing an RX reset assertion, zero TX resets, and an estimated `2 ms` relock time.

| Idle window | Receiver | Codeword delta | Corrected | Uncorrectable | Symbol errors across four lanes |
| --- | --- | ---: | ---: | ---: | ---: |
| 60 s before request | QSFP2 | 1,171,875,000 | 0 | 0 | 0 |
| 60 s after relock | QSFP2 | 1,171,875,000 | 0 | 0 | 0 |
| Separate 300 s check | QSFP2 | 5,859,695,703 | 0 | 0 | 0 |
| Same 300 s check | QSFP1 | 5,859,675,197 | 0 | 0 | 0 |

Both ports held lock across all `301` samples of the five-minute follow-up with no test traffic running. The decoder scored the paired 60-second windows as **`BOTH_CLEAN`**: because `CH1` logged zero corrections *before* the RX restart pulse fired, the earlier cold-boot fault never reproduced on this power-up, leaving no evidence on whether retraining clears an active `CH1` error state.

### One request can lead to more than one RX reset

Offline, the [readback decoder](../../d8s3/readback/report.py) passed five synthetic fault-replay tests covering slow module startup, loss of lock, unexpected counter jumps across windows, mode or lane-map mismatches, and pre-existing sticky flags. One hardware nuance remains: while the custom controller issues only one RX reset request, the CMAC reset logic includes an internal `750 ms` alignment watchdog that can trigger additional RX retries on its own. The decoder flags relock times at or above `750 ms`, as the controller's request bit alone cannot reveal how many internal resets occurred.

<a id="bar2-s3"></a>

## Windows BAR2 snapshots and EQDMA BAR0 register verification

### Dual BAR2 reads and per-endpoint `PF0`/`QID 0` ownership

With both links at Gen3 x8 and both optical ports locked, version `0.8` of the read-only diagnostic driver read `BAR2` twice from `PF0` on each endpoint (`45` words per snapshot, all four snapshots valid): `PORT1` mapped to `QSFP1` and `PORT0` to `QSFP2`. Snapshot sequence numbers advanced by `11` on both ports, returning endpoint status `0x82`, CMAC state `0xF183`, and lane map `0xD8`. DMA queues remained disabled. Whenever both host PCIe links are up, the FPGA interlock inhibits the onboard optical traffic generator (the earlier one-hour line-rate test ran on the standalone carrier with host links down), and the RX restart snapshots were collected separately with the [JTAG reader](../../d8s3/README_EN.md#readback).

Because each host endpoint exposes a single `PF0` whose queue numbering starts at `QID 0`, a queue ID by itself does not identify the physical port. Host software tracks two completely separate `PF0/QID 0` contexts keyed by endpoint device. Before touching hardware queues, a CPU-side behavioral model exercised BAR0 discovery and queue handshakes across `15,195` first-packet checks and `703` two-port fault-injection cases while the physical card's queues sat idle awaiting driver bring-up.

<a id="bar0-s3"></a>

### D8S3 · Identical BAR0 baselines and bounded write/restore checks

Next, a Windows user-space probe read 58 selected 32-bit words from `BAR0` on each endpoint. All 58 words matched bit for bit across the two devices:

| Field | PF0 on each endpoint |
| --- | ---: |
| Version | `0x01200000` |
| Queue count | 512 |
| Initial ring size register | 511 |
| Initial C2H buffer size register | 0 |

Against the Xilinx reference driver, version `0x01200000` identifies **EQDMA Soft**. In particular, the C2H buffer-size table entry powers up at `0`, meaning queue initialization has to program the EQDMA Soft CSR layout explicitly rather than assuming legacy QDMA reset defaults.

To verify bounded MMIO writes across both `BAR0` apertures without starting queues, user-space test driver `0.8.3.0` modified three tail table entries on each `PF0` in ascending offset order—reading back each word immediately after writing—and then restored the original values in reverse order starting from `0xAEC`:

| BAR0 offset | Original | Read after write | Restored |
| --- | ---: | ---: | ---: |
| `0x23C` | 511 | 257 | 511 |
| `0x240` | 511 | 513 | 511 |
| `0xAEC` | 0 | 2048 | 0 |

An independent 58-word sweep per endpoint afterwards confirmed all **116 words matched their pre-test values**, with both links holding at Gen3 x8 and zero WHEA events logged. These tests exercised register MMIO only—no descriptors were posted and no host-memory DMA occurred—while offline KMDF static checks and a WDF dry-run driver package were prepared locally for the next stage. The package was not installed. No traffic was sent, the host stayed up and flash was untouched.

## D8S4 ·Why the last C2H beat can’t tell us when to stop

QDMA can accept the last C2H beat with `TLAST` asserted while holding `TREADY` low on the completion (`CMPT`) stream. The two streams have independent flow control. Tearing down the receive queue as soon as the payload interface goes idle risks stranding that trailing completion.

Each [D8S4 (P13) endpoint](../../d8s4/README_EN.md) has its own `PF0` and `QID 0`. On `STOP`, the endpoint lets in-flight packets finish, injects a single-beat, 64-byte (512-bit) internal marker into the local QDMA C2H stream, and holds off completion until both the local marker `CMPT` handshake and a matching `opcode=0` reply on `QSTS` have been observed. Software still has to check queue state before reclaiming buffers.

Although `QSTS` can arrive on the exact clock cycle the marker completion handshakes, software does not see `STOP` complete on that cycle—the endpoint still drops its datapath enable, waits out a quiet counter, and synchronizes the status back into the 125 MHz `BAR2` register domain.

One watchdog covers marker injection, payload acceptance, completion acceptance and the wait for `QSTS`. Changing states does not restart the timer. The controller ignores other opcodes. It latches a fault on timeout or on an early, duplicate or mismatched `opcode=0` reply.

Both endpoint datapaths and both C2H marker controllers passed XSim tests under backpressure, bad replies, watchdog timeouts, and packet-ID wraparound while the physical card continued running `D8S3`.

### CPU first-frame replays from card defaults and asynchronous RTL co-simulation

Once the `BAR0` write-restore check wrapped up on `D8S3`, read-only UMDF driver `0.8.4.0` sampled `95` initial EQDMA register values from each endpoint. The two sets matched word for word with clean Windows PnP status. Feeding those live hardware defaults into the CPU behavioral model, I posted `256` receive descriptors per endpoint, simulated one bidirectional frame exchange, and verified that shutdown waited for both queues to drain—passing all `76` checks across `46` EQDMA scenarios without programming DMA addresses, writing queue contexts, or ringing doorbells on the card.

XSim ran both packet adapters on independent asynchronous clocks, cross-connecting their CMAC interfaces through a link model while the lab's Windows C codec generated test frames and verified peer payloads and raw completions. Each direction carried `255` 64-byte frames (`510` frames and `510` completions total), matching every transfer and rejecting all `1,530` injected malformed samples.

At queue shutdown, both endpoints injected marker `ID 256` right after frame `255`, and the testbench deliberately staggered the two `QSTS` replies to verify that one endpoint stayed pending while its peer stopped cleanly. The testbench modeled QDMA, the optical link, completion color bits and `QSTS`. Those results came from the Windows C harness. The [public testbench](../../d8s4/sim/wire.sv) uses Python to generate and check vectors.

In parallel, the `KMDF 0.9.4` driver package passed offline builds, API/INF static checks, and `1,280` CPU unit tests covering buffer allocation, descriptor ring handling, and teardown.

### Pre-opt netlist audit and offline EQDMA `CMPT W4[18]` checks

After `link_design` I checked the pre-optimization netlist and found two separate C2H drain controllers—one per optical port—alongside an independent `PF0` on each host endpoint.

I added an EQDMA 5 configuration branch that sets the completion-context direction bit (`CMPT W4[18]`) following Xilinx's Linux RX queue setup while retaining polling under Windows. When simulated context readback deliberately dropped that bit, the doorbell guard kept both endpoints from ringing their doorbells. The standalone context encoder passed `24` CPU test vectors and all `76` integration replays passed. Whether that context layout behaves identically under real host DMA still required an on-card run, and the offline replay provides no evidence tying `CMPT W4[18]` to earlier Windows crashes.

<a id="d8s4-route"></a>

### D8S4 · Post-route checkpoint audit: 1 ps design-wide hold slack and local controller margins

Vivado routed `512,851` nets across the design. Reopening the routed checkpoint in an independent verification pass confirmed zero routing errors, design-wide `WNS` of **+0.019 ns**, `WHS` of **+0.001 ns**, and worst pulse-width slack (`WPWS`) of **0.000 ns**.

Examined in isolation, the two new C2H drain controllers—each built from `43` flip-flops clocked on its local endpoint's 250 MHz stream domain—had comfortable internal setup and hold margins:

| Drain controller | Worst setup slack | Worst hold slack |
|---|---:|---:|
| First | +0.352 ns | +0.059 ns |
| Second | +0.236 ns | +0.056 ns |

Although Vivado noted three incomplete placement references on global clocks, auditing the final checkpoint verified that all `70` clock definitions matched `D8S3` and all `10,579` clock-net entries reported `ROUTED`. Critical CDC findings stayed confined to the same `18` historical destinations with zero additions. The GTM RX restart pulse still fanned out exclusively to `QSFP2`, and all `247` cross-clock snapshot paths met timing. An independent pin-to-pin recheck of all `371` QDMA methodology paths passed as well, with `+0.191 ns` minimum setup slack inside that QDMA subset (full-design WNS remained `+0.019 ns`).

The offline build then exported verified `.bit`, `.ltx`, and `SPI x4` `.mcs` artifacts: all `37,140,884` bytes of configuration payload extracted from the `.mcs` file matched the `.bit` payload byte for byte, with full-sector `D8S3` rollback files staged locally.

<a id="d8s4-preflight"></a>

### A minute at idle before replacing D8S3

Before touching flash, I logged a one-minute idle baseline with `D8S3` still active on the card: both PCIe links were up at Gen3 x8 under the read-only `0.8.4.0` driver, and both optical ports held lock for `60 seconds` with zero new corrected or uncorrectable FEC codewords and zero symbol errors on any lane (no test traffic sent). Offline builds and fault-injection tests also passed for the `UMDF 0.8.5` read-only driver candidate (`95` `BAR0` words and `45` `BAR2` words per endpoint), along with offline checks on the `D8S4` flash sectors and `D8S3` recovery image.

<a id="d8s4-flash"></a>

### D8S4 · Verifying the first 40 MiB of FPGA configuration flash

Before programming, the first 40 MiB matched the previous D8S3 post-write readback byte for byte. A separate D8S3 rollback package covers complete sectors.

The SPI x4 update covered the first 567 sectors of 64 KiB each. The 37,140,884-byte configuration payload left 18,028 bytes at the end of the last sector, which retained their original contents. After Vivado reported a successful Program/Verify, an independent 40 MiB readback matched the expected contents byte for byte. All 4,802,156 bytes following the payload in that range were unchanged, including the tail of the last sector.

The host stayed up throughout programming and logged no new WHEA events. I closed the programming session after readback.

<a id="d8s4-boot"></a>

### D8S4 · First boot from flash after host shutdown

D8S4 loaded automatically when the host powered back on. The checks were read-only. Both the initial and final reads returned `USERCODE=0x44385334`, `DONE=1` and `EOS=1`. VCCINT measured 0.850 V. Windows enumerated two independent endpoints, each at Gen3 x8.

Windows crashed once during startup with stop code `0x50`, before the driver change. The cause remains unknown. Successful enumeration afterwards leaves host stability an open question.

Both modules were detected with `LPMode=0`. Each receiver held lock on all 61 samples over 60 seconds at idle. Neither port recorded additional corrected or uncorrectable FEC codewords, lane symbol errors or FCS errors. **The QSFP1 uncorrectable codeword counter read 3 at both ends of the window.** The samples do not establish when those errors occurred.

<a id="d8s4-umdf"></a>

### D8S4 · Reading BAR0 and BAR2 from Windows

After saving a local copy of 0.8.4, I installed the read-only UMDF 0.8.5.0 diagnostic driver on both `10EE:9048` endpoints. Each PF0 had its own Gen3 x8 link and Windows reported problem code 0 for both. No WHEA events or crashes occurred during installation. The earlier `0x50` crash predates the driver change and remains unexplained.

The next two snapshots covered a separate 8.390-second interval. All 95 BAR0 entries per endpoint matched the initial values measured on D8S3. Both 45-entry BAR2 records passed validation. Each endpoint returned the D8S4 identifier `0x44385334` at `BAR2 + 0x5038`. Both ports reported CMAC flags `0xF183` and lane map `0xD8`.

| Port | Codewords | Corrected / uncorrectable codewords | FCS errors | Symbol errors per lane |
|---|---:|---:|---:|---:|
| QSFP2 | 163,085,935 | 0 / 0 | 0 | 0 on all four |
| QSFP1 | 164,062,497 | 0 / 0 | 0 | 0 on all four |

These deltas cover only the two Windows snapshots, separate from the 60-second boot check. The cumulative uncorrectable count on QSFP1 stayed at 3. Codewords accumulate even on idle links. This test exercised register reads only, with no host memory DMA or test frames.

### D8S4 · Checking BAR0 defaults before loading KMDF 0.9.4

Both rounds of BAR0 reads from UMDF 0.8.5.0 matched the defaults expected by KMDF 0.9.4. Reading 95 entries twice on each endpoint gave 380 matches. The previous driver was backed up and verified locally. The offline run passed 1,280 CPU tests and 74 negative deployment tests.

<a id="d8s4-kmdf"></a>

### D8S4 · KMDF on both endpoints and a CPU copy in each direction

On the next D8S4 boot, both PCIe links negotiated Gen3 x8. Each optical receiver held lock on all 61 samples over 60 seconds at idle. Corrected and uncorrectable FEC codeword counts and per-lane symbol error counts stayed flat. Windows logged no new WHEA events.

KMDF 0.9.4 loaded on both endpoints with Windows problem code 0. Each endpoint allocated 1,064,960 bytes of WDF common buffer space with 257 descriptor ring entries, 385 completion ring entries and 256 RX buffer rows. The driver performed 623 reads per endpoint against the 95-entry register baseline.

The CPU copied one 64-byte frame from each endpoint’s TX buffer to the other’s RX buffer. Both payloads matched, and the driver released the resources in reverse allocation order. The hardware never received the buffer addresses. FPGA DMA stayed disabled for this test.

<a id="d8s4-first-dma"></a>

### D8S4 · First hardware DMA frames in both directions, stopped before ACK

With KMDF 0.9.5, both endpoints negotiated Gen3 x8 and Windows reported problem code 0 on each. Hardware DMA transferred one 64-byte frame in each direction. Each receive buffer matched the frame sent by the opposite endpoint byte for byte.

Both endpoints reported `H2C CIDX=1` and `C2H CQ PIDX=1`. TX, RX and good frame counts each advanced by one on both ports. Neither port recorded new corrected or uncorrectable FEC codewords, FCS errors or symbol errors.

**Both frames passed verification, but the full test failed.** The pre-ACK check on PORT0 found a mismatch in completion context word W4. The driver did not log the actual value. There is no way to tell which bits differed or to attribute the mismatch to `W4[18]` or the earlier crash. The test stopped before completing the ACK, marker drain or cleanup. Both mappings were retained. No further work was submitted or retried.

<a id="d8s4-idle-recheck"></a>

### D8S4 · Two idle checks after restart, QSFP1 still under review

KMDF 0.9.5.0 loaded on both endpoints after the restart. Windows reported problem code 0 on each. Both PCIe links were up at Gen3 x8, with the host datapaths disabled again.

The first QSFP1 sample already showed a prior loss of lock, 4,009 corrected codewords and 15 uncorrectable codewords. In each of two separate 60-second idle windows, both receivers held lock on all 61 samples. Neither port recorded any additional corrected or uncorrectable codewords, symbol errors or FCS errors.

The samples cannot date the earlier loss of lock or errors, so QSFP1 remains flagged `REVIEW_REQUIRED`. No DMA transfers were retried. The PORT0 pre-ACK W4 mismatch remains unexplained and marker drain is still unverified.

<a id="d8s4-cq-ack"></a>

### KMDF 0.9.6.0 · Both endpoints acknowledged completions and returned STOP markers

Each endpoint sent one 64-byte frame by hardware DMA. Both received frames matched the opposite endpoint's payload byte for byte. TX, RX and good-frame counts each advanced by one on both ports. Neither port logged new FEC corrections, uncorrectable codewords or other errors.

Both CQ acknowledgements and both STOP marker checks passed. The two host datapaths on the FPGA were disabled, but the PORT0 C2H hardware status word still read `0x300`. That left queue drain unconfirmed, so both mappings stayed in place. This was a single-frame test in each direction.

<a id="d8s4-rx-w1"></a>

### KMDF 0.9.6.1 · TX and credit counters cleared, PORT0 RX W1 stayed at 0x300

Both PCIe links negotiated Gen3 x8. During a separate 60-second idle check, both receivers held lock on all 61 samples. Neither port logged any new corrected or uncorrectable FEC codewords or symbol errors.

Each endpoint sent one 64-byte frame by DMA and received the other endpoint’s frame intact. Both CQ acknowledgements and STOP marker checks passed. After STOP, TX status and credit counts read zero on both endpoints.

This run added commands to invalidate the hardware and credit contexts. PORT0 still returned `0x300` in RX hardware context word 1 afterwards. The test stopped before the final check on PORT1. Both mappings remain in place under `DMA_HOLD` pending confirmation that the queues have drained.

One frame consumed just one entry in each receive ring. The next check is whether the remaining state reflects descriptors waiting for packets or DMA operations still in flight.

<a id="d8s4-255-model"></a>

### KMDF 0.9.6.2 · Modeling 255 frames per direction

The single-frame run left PORT0 RX W1 at `0x300` after STOP. To get a baseline for comparison, the new driver samples RX state before the first frame. The FPGA design stays at D8S4.

The experimental Windows driver built offline. The model covered 255 frames per direction, 510 in total, each 64 bytes long, with a completion for each frame. All 8,690 queue fault-injection cases, 101,740 frame checks and 138 deployment error cases passed.

<a id="d8s4-255-hardware"></a>

### KMDF 0.9.6.2 · All 510 frames matched, but RX W1 still read 0x300

With D8S4 on the card and both PCIe links at Gen3 x8, the Windows driver sent one batch of 255 frames in each direction. Every 64-byte frame and its completion checked out. Both CQ ACK counts reached 255 and both STOP marker checks passed. Neither corrected nor uncorrectable FEC codeword counts increased during the run.

The hardware RX descriptor fetch index reached 255 and the credit count fell to zero. After STOP, RX context word 1 on the first endpoint still read `0x300`, just as it had in the single-frame test. The run stopped before the second endpoint reached its final check. Queue drain remains unconfirmed. Both mappings were retained and automatic retries were disabled.

An offline regression test now covers this failure and passes. The card ran only one batch per direction. Repeated DMA and sustained throughput remain untested, and the driver is still experimental.

<a id="d8s4-staged-go"></a>

### KMDF 0.9.6.3 · Four checkpoints in one GO

The 0.9.6.2 hardware run sent all 255 frames per direction in one batch. To see how the receive queues change as descriptors are consumed, 0.9.6.3 splits submission into four stages under one `GO`. Each endpoint reaches cumulative frame counts of **1, 32, 128 and 255**. Both endpoints must pass validation before the next submission. The total stays at 255 frames of 64 bytes per direction.

The test can record up to 15 sets of RX queue observations per endpoint. It also tries an invalidation sequence based on OpenNIC. The idle check requires both endpoints to report idle together on three consecutive samples, followed by an independent recheck.

The offline build and regression suite passed, including 12,608 queue-access fault injections, 102,500 frame checks, 307 deployment error cases and an integration test for the report parser.

<a id="d8s4-staged-board"></a>

### KMDF 0.9.6.3 · RX W1 changed on the first frame

Both endpoints negotiated Gen3 x8. Within one GO, each direction reached cumulative totals of 1, 32, 128 and 255 frames. All 510 payloads (64 bytes each) and their completions matched. Both endpoints passed ACK and STOP marker checks. Corrected and uncorrectable FEC counts stayed flat.

The 15 RX samples per endpoint showed W1 moving from `0x200` to `0x300` on the first frame. It still read `0x300` at the final check. Queue drain remains unconfirmed. Both endpoints remain in `DMA_HOLD` with their mappings retained.

An offline replay and eight negative cases were added. This finite run did not test ring wraparound, sustained throughput or operation as a network adapter.

<a id="d8s4-rx-writeback"></a>

### KMDF 0.9.6.4 · RX writeback and the last entry

The 0.9.6.3 hardware run left RX queue drain unconfirmed on both endpoints. The 0.9.6.4 candidate follows the Windows reference implementation for RX writeback and the final-entry check. It limits the activity threshold based on the actual prefetch depth and samples additional RX counters. The existing safeguards for both endpoints remain in place.

The offline model passed 12,898 access fault injections, 102,500 frame checks and 395 deployment error cases.

<a id="d8s4-writeback-board"></a>

### KMDF 0.9.6.4 · Both RX hardware contexts still read 0x300 in W1

The card ran D8S4 with two Gen3 x8 links. Each direction carried one batch of 255 frames, 64 bytes each. All 510 payloads matched. Both endpoints passed CQ acknowledgement and STOP marker checks. FEC error counts stayed flat during the run.

RX hardware context W1 still read `0x300` on both endpoints. The driver retained both mappings. Safe queue drain remains unconfirmed and sustained throughput has yet to be measured.

<a id="d8s4-prefetch-board"></a>

### KMDF 0.9.6.5 · Matching fetch counts, unchanged RX status

Disabling low-latency prefetch per queue brought three readings into line. Credits, fetched and fetch CIDX went from `303 / 279 / 255` to `255 / 255 / 255`. The final RX hardware context W1 still read `0x300`. The driver kept the DMA buffers for both endpoints.

D8S4 ran over two Gen3 x8 links. Each direction carried 255 frames of 64 bytes. All 510 frames matched, both endpoints passed CQ ACK and STOP, and FEC error counters showed no increase. Matching fetch counts alone could not establish that the queues had drained.

### KMDF 0.9.6.6 · Tracking RX state through invalidation

The next build follows the PG302 invalidation order and records RX state at each iteration. A conditional read-only check adds one second of observation. The offline build and model tests passed. Hardware testing, safe driver replacement without a reboot and sustained throughput measurements are still pending.

<a id="d8s4-recovery-model"></a>

### KMDF 0.9.6.7 · Rechecking a held queue without rebooting

The candidate passed an offline build, static analysis and simulated two-endpoint replay. It rechecks held queues during the same boot, exercises queue recreation on both endpoints for up to 16 batches and checks normal unload after sealing the queues. The model covered 60 recovery attempts and 4,104 injected access failures.

<a id="d8s4-recovery-board"></a>

### KMDF 0.9.6.7 · First hardware run and three delayed checks

Both PCIe links trained at Gen3 x8. Neither optical port recorded new FEC or symbol errors during a 60-second idle check. Each direction carried 255 frames of 64 bytes. All 510 frames matched, and both endpoints passed CQ ACK and STOP marker checks.

All 110 initial RX W1 reads per endpoint returned `0x300`. Three later checks still did not establish that the driver could safely release the buffers. Both DMA mappings stayed in place. The hardware test stopped before queue recreation or driver unload. This short transfer did not measure sustained throughput.

<a id="d8s4-wrap-model"></a>

### KMDF 0.9.6.8 · One more descriptor after 255 frames

The previous hardware run stopped after 255 frames per endpoint. The new model adds one frame per endpoint to exercise descriptor wrap, advances the completion acknowledgement to 256 and records each recovery stage. If RX W1 still reads `0x300` after wrap, the driver retains both mappings.

The build and offline regression passed.

<a id="d8s4-wrap-board"></a>

### KMDF 0.9.6.8 · Descriptor index wrapped, RX W1 stayed at `0x300`

With the driver installed on both Gen3 x8 endpoints, each port sent 256 frames and received 256 from its peer. All 512 frames of 64 bytes matched. CQ ACK reached 256 on each endpoint and both STOP checks passed. An independent SmartLynq read after the run showed 256 good frames per port.

QSFP1 had a loss-of-lock flag from earlier in the boot, so the original `S4_REVIEW_REQUIRED` result stands. Neither port logged new FEC or FCS errors during the separate pre-test intervals totaling seven minutes, the transfer itself or the 60-second follow-up.

The descriptor index wrapped from 255 to 0 and credits fell to zero. All 110 RX W1 reads on each endpoint still returned `0x300`. Three delayed recovery attempts reproduced the same result. The driver retained both DMA buffers. Queue recreation and driver unload were never reached. This run verified a single descriptor wrap. It did not measure sustained throughput.

<a id="d8s4-clear-model"></a>
### KMDF 0.9.6.9 · RX software context clear

The preceding hardware run used 0.9.6.8. RX W1 stayed at `0x300` on both endpoints after descriptor wrap, so the driver retained both DMA buffers. The 0.9.6.9 candidate replaces `INV` with `CLEAR` on the RX software context and still requires both endpoints to be idle before releasing either buffer. It passed the offline build and fault injection tests. The package was test-signed and verified locally before installation.

### Dual-endpoint traffic and queue shutdown in the CPU model

An empty completion queue on the last poll left a race in the separate continuous-traffic branch. A receive completion could arrive just after that poll, by which time the driver had already closed the receive pool.

During shutdown the driver now acknowledges late completions without replenishing the RX ring. It keeps buffers backing outstanding NDIS `NET_BUFFER_LIST` objects until NDIS returns them. Cancellation blocks further RX descriptor posts.

The CPU model ran 131,584 frames per endpoint and passed 88 fault cases involving delayed state changes and eight cancellation interleavings. The integrated NDIS and ring replay ran 65,553 frames per endpoint in each of two scenarios, one with normal shutdown and one with RX W1 stuck at `0x300` on both endpoints. AddressSanitizer reported no errors in either replay. Both runs used simulated queues.

<a id="d8s4-clear-board"></a>
### KMDF 0.9.6.9 · Draining and rebuilding both queues without a reboot

With 0.9.6.8, invalidating the RX software context (`INV`) left RX W1 at `0x300` for all 110 polls on each endpoint. With `CLEAR` in 0.9.6.9, both endpoints went from `0x300` to zero and stayed there for three consecutive reads in each round.

The driver released the DMA buffers, rebuilt both queues in place and ran the same full-ring test again. No driver removal, reboot or flash update was needed. Each endpoint transmitted 256 64-byte frames and received 256 from its peer per round. All **1,024 transfers** matched across the two rounds. Both sides passed CQ ACK, marker, STOP, credit and buffer release checks with no new FEC corrections. The final state was `ready`, with `completed=2` and `held=0`.

These were two bounded hardware DMA runs. Sustained traffic, line rate and NDIS networking remain untested.

<a id="d9-switch"></a>
## D9 · A 512-bit AXI-Stream frame switch

By default, each optical port still connects directly to its own x8 host endpoint. Optical loopback, cross-port forwarding and the Arm datapath require explicit enablement. The Arm path uses static steering by source and destination MAC address and round-robin receive arbitration at frame boundaries. It does not implement LACP.

The switch RTL passed a 13,360-frame simulation. Running the two MACs on asynchronous clocks exposed a bubble inside a 65-byte frame. On a 512-bit bus, the first beat carries 64 bytes and the second carries just one. The fix removed the idle cycle between them.

A separate four-clock simulation split 1,024 frames evenly across the two paths and reclaimed all 1,024 frames and 1,024 completions. This exercised the FPGA logic with a simulated Arm peer. Arm boot and link training remain untested.

### Forwarding after an Arm clock interruption

The integration test stopped and restarted the Arm clock. Forwarding stayed off when the clock returned. The grant issued before the interruption was no longer valid. D9 now monitors the Arm clock, supports grant revocation and times out stalled waits. The optical self-test also has a runtime limit.

Vivado completed top-level synthesis of the three QDMA instances, two CMACs and frame switch with no errors or critical warnings.

### SW3 · All setup violations fell in the CMAC0 clock domain

All three PCIe blocks, both CMACs and the switch fit in one SLR. Vivado routed all 551,824 nets with no routing errors. The 300 MHz switch domain had +0.068 ns of setup slack. Across the full design, WNS was **−0.152 ns**. All 1,838 setup violations were in the CMAC0 clock domain.

### SW4 · 57 setup violations remain

SW4 retains all three independent PCIe links, both CMACs and the packet switch. Vivado routed all 553,206 nets.

| Build | 300 MHz switch WNS | Overall WNS | Overall WHS | Setup violations |
|---|---:|---:|---:|---:|
| SW3 | +0.068 ns | −0.152 ns | — | 1,838 |
| SW4 | +0.172 ns | −0.065 ns | +0.003 ns | 57 |

The remaining setup violations cluster in CMAC0. SW4 still misses timing. Reopening the routed checkpoint reproduced the −0.065 ns WNS and all 57 setup violations. CDC and TIMING-7 issues remain open while other placement runs continue.

### SW6 · Wide-bus enables and frame length prediction

SW6 revised the wide-bus enable logic and frame length prediction while keeping both x8 host links, the Arm path and on-chip switching between the optical ports. Both ports passed all five simulation scenarios. The Arm test split 1,024 frames evenly between the ports and returned all 1,024 completions. A separate cycle-by-cycle comparison of the TX FIFO matched for 34,630 cycles.

The tests used models for QDMA and the physical interfaces. Post-route timing for SW6 remains unverified. D9 has not been flashed or tested on hardware, so there are no measured throughput figures.

### SW9 · Common-clock routing results

Post-route optimization did not improve SW4. Two further pipeline changes are queued for evaluation.

The common-clock SW9 build completed `route_design`. The router reported **WNS +0.013 ns and WHS +0.010 ns**, with zero TNS and THS. The full SW9 post-route report confirmed both slack values. Sign-off still requires reopening the routed checkpoint, checking the three critical constraint warnings and reviewing the CDC and methodology reports.

### SW10 · TX completion register simulation

The XSim testbench used the actual XPM implementation to check the new TX completion register block over 10,384 frames. The 12-bit counter wrapped twice. None of the 134 drain checks signaled completion early. The test also covered three reset-induced aborts. The block still awaits implementation.

The card was unchanged. Arm-side PCIe enumeration and forwarding remain untested, and Linux was not updated.

### Packet Fabric and receive-only UART2 checks

The [QDMA configuration review](../pcie/README_EN.md#d9-pf) placed both functions of the dual-PF interface on the FPGA-to-LX2162A link. Each host endpoint has only PF0. MAC-based steering applies within Arm mode. It cannot send traffic to Arm and the host at the same time.

The receive-only UART2 monitor passed top-level syntax checks, ring buffer and AXI readout tests, and a Tcl dry run. It has yet to go through synthesis or run on the card. Linux work so far consists of an offline review of the public SDK sources and board configuration.

<a id="d9-candidates"></a>
### Standalone experiments outside SW9

- **Control mailbox.** A prototype connects a proposed host PF1 to Arm PF0. Bidirectional XSim tests covered access permissions, partial writes, clock pauses and isolation from host PF0.
- **Selective mirroring.** Standalone RTL simulation exercised both optical ports with filters on MAC addresses or the outer EtherType. If the mirror path backs up, it drops the entire copy and increments a drop counter.
- **Additional onboard 25G link.** Only FPGA resource reservation and IP generation have been checked.

The management mailbox and PF routing logic, the two-port mirror and a RAM example with 4 KiB per direction have each been synthesized separately. The RAM example does not implement a full non-transparent bridge (NTB) or an external DDR datapath.

### A 256 KiB RX payload queue in UltraRAM

The queue uses a single clock and stores 512 data bits plus 64 bits of metadata per beat. A standalone implementation routed at a 250 MHz target used eight UltraRAM blocks. XSim covered a full queue, randomized backpressure, pointer wrap and reset.

These prototypes remain outside the full SW9 design. No throughput measurements or flash updates were made.

## Next steps

Sustained traffic on both ports remains to be tested. The earlier W4 mismatch remains unexplained. The FPGA has a dedicated PCIe x8 link reserved for the onboard Arm processor, separate from the two host links. The Linux port will start once FPGA timing closes and the remaining critical issues are resolved.
