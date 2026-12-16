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

[Seven controller replies](../../d8s1/#english) narrowed the search. Both cages returned `0x9C` on each GPIO read and `0x07` for CMS. Both modules were present, power was enabled and reset was inactive. But both `LPMode` pins were high. In all 31 samples over 30.009 seconds, PCS block lock stayed at `0/20` on each port. Neither receiver reached FEC alignment or counted a single codeword.

A module can override its low-power input. D8S1 changed the UART handshake with the controller, and the capture included neither the override bits in byte 93 nor measurements of power draw or optical output. The next experiment was to drive `LPMode` low and compare receiver status before and after that change within a single boot.

## 16 December · Simulating module startup

The [D8S2 sequencer](../../d8s2/#english) checks each module, clears LPMode and reads both GPIO registers back. In the UART simulation the first I²C read failed and the retry succeeded. The sequencer never automatically retries an unacknowledged write, since the controller may have applied it already. Simulated GPIO readback changed from `9C/9C` to `99/99`.

## 16 December, 06:25 JST · Synthesis complete

The netlist retained both host QDMAs and both CMACs. Vivado estimated 734 LUTs and 525 FFs for the startup sequencer. The same three warnings appeared as in the previous build. Two concern overridden constraint properties. The third references constraints for a converter no longer instantiated. I’ll recheck the applied constraints during implementation.

On hardware I'll check the pin levels first, then PCS lock and FEC alignment at idle. Once both links are stable I'll start traffic and compare the counters.

## 16 December · Incremental implementation

Design linking and physical mapping checks passed. The new controller diagnostic window uses the 50 MHz clock. After `opt_design`, Vivado started importing the routed D8S1 checkpoint as a placement and routing reference. D8S2 needs its own post-route timing report.

## 16 December · Post-placement timing estimate

Vivado finished incremental placement with an estimated WNS of **+0.014 ns** at the original clock targets. With only 14 ps of estimated setup margin, the routed net delays could change the result. Final STA will follow routing. The three constraint warnings are still open, and the card is still running the previous image.

## 16 December · First routing pass

The router estimated 19 ps of setup slack, up from 14 ps after placement. Hold slack was just 4 ps.

| Router estimate | WNS | TNS | WHS | THS |
|---|---:|---:|---:|---:|
| First pass | +0.019 ns | 0 ns | +0.004 ns | 0 ns |

Vivado flagged a new issue with global clock routing guidance. The three earlier constraint warnings are still open. The clock warning warrants a separate check with the routed DCP reopened.

## 16 December · D8S2 post-route timing

Vivado routed all 508,948 routable nets without routing errors. Setup and hold slack matched the router estimates. The pulse-width check had no margin at the reported precision.

| WNS | WHS | Minimum pulse-width slack | Minimum bus skew slack |
|---:|---:|---:|---:|
| +0.019 ns | +0.004 ns | 0.000 ns | +1.066 ns |

DRC reported no errors or critical warnings. The 18 critical CDC source/destination pairs and three TIMING-7 clock pairs were all present in D8S1.

## 16 December · Checking clock routing after warning 35-4475

Vivado issued global clock routing guidance warning `35-4475` during incremental implementation. I reopened the final routed DCP and checked every net without using cached results.

| Check | Result |
|---|---|
| Routing status | `ROUTED_FULLY=1`, `ERRORS_IN_ROUTES=0` |
| Clock definitions and periods | All 70 matched the original report |
| Global clock nets | All 10,546 `GLOBAL_CLOCK` records showed `ROUTED` |
| Independent STA and DRC | All four margins above matched. DRC again reported no errors or critical warnings. |

Vivado could not replay one TX optimization from the reference design. The worst setup and hold slacks across the 2,323 affected registers were both positive. With the clock definitions, routing and timing checked independently, I accepted this route and kept the warning in the log.

## 16 December · QDMA timing review and bitstream generation

The 371 QDMA methodology findings fell into three groups of 121, 138 and 112 paths. I rechecked each path using its original start pin, end pin and associated clocks. All 371 passed. The worst setup slack in this subset was **+0.191 ns**. Design-wide WNS remains **+0.019 ns**.

Both host endpoints target Gen4 x8. The board still runs the previous image, so the negotiated speed of each D8S2 link remains untested.

## 16 December · Bitstream and debug probes

The pre-bitstream DRC reported zero errors. Vivado wrote the SPIx4 bitstream and debug probes and reported `Bitgen Completed Successfully`. At that point the `write_bitstream` process had yet to exit.

## 16 December · Checking the flash image and rollback package

The bitstream, debug probes and MCS file passed consistency checks. The rollback package passed offline verification as well.

The D8S2 image ends partway through a flash sector. Since an erase affects the entire sector, the prepared image preserves the D8S1 bytes beyond the end of the new bitstream. The update plan covers only the sectors occupied by D8S2.

## 16 December · D8S1 baseline before the update

I checked the JTAG USERCODE before switching to the temporary SPI bridge. It matched D8S1. VCCINT measured 0.847–0.850 V, both endpoints negotiated Gen3 x8 and both drivers reported normal status. Windows logged no WHEA events from host boot through this check.

The same checks will be repeated after the update.

## 16 December · Backup verified before programming D8S2

I compared the 40 MiB backup from the temporary SPI bridge with the verified readback from the previous D8S1 write. Every byte matched. I also reread the first 4 KiB and the last sector separately. Both matched, and the host logged no WHEA events or unexpected restarts after the bridge came up.

With the D8S1 backup verified, I started programming D8S2.

## 16 December · D8S2 flash programming and verification

Vivado reported success after 11 minutes 35 seconds for Program/Verify. I then read back the entire 40 MiB independently.

## 16 December · Verifying the bytes beyond the payload

The SHA-256 digest of the full readback matched the expected value. I also compared all 4,810,684 bytes after the payload against the D8S1 backup. Every byte matched, including the unused tail of the last programmed sector.

The host boot time stayed the same throughout the update. Windows logged no new WHEA events or bug checks.

## 16 December · Reloading the FPGA with the host running

I triggered a single reload from flash through SmartLynq, then read the configuration status three times. Each read showed `DONE=1`, `EOS=1` and the D8S2 USERCODE, `0x44385332`. VCCINT measured 0.847–0.850 V. The host stayed up and the system log showed no anomalies.

A cold boot and Windows re-enumeration still need separate tests.

## 16 December · One more read on hardware than in simulation

GPR2 logged 71 requests on the card versus 70 in the UART simulation. The difference was a second module ID retry. In simulation only the first port needed one. On hardware the controller returned `0x05` on the first ID read on each port. Both reads succeeded on retry. All four masked writes ran exactly once.

GPIO readback changed from `0x9C` to `0x99` on both FTLC9559REPM modules. Both had power enabled, reset released, `ModSelL=0` and `LPMode=0`.

## 16 December · Both receivers locked after the FPGA reload

On the earlier boot, both MAC clocks were running but neither receiver counted a single FEC codeword in 30 seconds. With D8S2 loaded, each receiver counted over a billion codewords in a minute at idle.

| Port | Locked samples in 60 s | FEC codeword delta | Corrected / uncorrectable delta | Symbol errors per lane |
|---|---:|---:|---:|---:|
| QSFP2 | 61/61 | 1,172,046,628 | 0 / 0 | 0 on all four |
| QSFP1 | 61/61 | 1,171,888,046 | 0 / 0 | 0 on all four |

Both PCIe link indicators were up in all eight samples. Windows logged no new WHEA events. The host stayed running.

No test frames were sent. The [one-hour line-rate run](../../d8/results/endurance_verified.txt) used D8. D8S2 throughput remains unmeasured.

## 16 December · Two counter wraps in a five-minute idle capture

The FPGA stayed on the same boot for two separate idle captures, first 60 seconds and later 300 seconds. There was no reset or parameter write between captures. The startup records matched byte for byte.

| Port | Locked samples in 300 s | FEC codeword delta | Corrected / uncorrectable delta | Symbol errors per lane |
|---|---:|---:|---:|---:|
| QSFP2 | 301/301 | 5,859,591,389 | 0 / 0 | 0 on all four |
| QSFP1 | 301/301 | 5,859,454,483 | 0 / 0 | 0 on all four |

Both 32-bit codeword counters wrapped twice during the longer capture. To verify the totals, I calculated the difference between consecutive one-second samples modulo 2³² and summed all 300 deltas.

Both PCIe links reported up in all 32 checks. VCCINT ranged from 0.847 to 0.850 V and die temperature from 49.6 to 57.0 °C. The host stayed up with no new WHEA events. The JTAG session is closed.

No test frames were sent in either window. D8S2 throughput remains unmeasured.

## 16 December · PCIe enumeration after a full power cycle

After a full power cycle, Windows enumerated two `10EE:9048` endpoints on separate PCIe root ports. Both advertised Gen4 x8 and negotiated **Gen3 x8**. The read-only diagnostic driver (0.8.0.0) reported OK with problem code 0 on both devices.

Windows logged an unexpected shutdown with `BugcheckCode=0`. There were no corresponding WHEA or BugCheck events. Both idle captures (60 s and 300 s) predate the power cycle.

## 16 December · D8S2 boots from flash after a power cycle

No FPGA reload command was issued after power-up. SmartLynq read `USERCODE=0x44385332`, `DONE=1`, `EOS=1` and `BOOT_STATUS=1`, confirming that D8S2 booted automatically from flash.

The initial `0x41` message was 19 bytes long. On each port the controller returned `0x05` on the first module ID read. One automatic retry per port returned complete identification data. Both GPIO values changed from `0x9C` to `0x99`, with `LPMode=0` on both modules.

### First idle capture after the cold boot · 60.004 seconds

Both ports showed lock in all 61 samples. The QSFP2 receiver recorded corrections in every one of the 60 one-second intervals. Neither idle capture before the power cycle showed any corrections.

| Counter delta | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Corrected codewords | 572,434,040 | 0 |
| Uncorrectable codewords | 0 | 0 |
| Symbol errors | 680,616,022 | 0 |

FEC corrected **48.84% of the 1,171,990,227 codewords** received at QSFP2. This fraction counts codewords and cannot be interpreted as a bit error rate (BER). No test frames were sent, so this capture gives no packet loss measurement.

All 680,616,022 symbol errors were on FEC lane 0. The lane map stayed at `0xD8`. With the current D8S2 routing, that maps to **QSFP2 RX CH1**. The earlier OPT5 issue affected CH2 on the same receiver.

### Four idle captures after one cold boot

These four read-only captures were separated by gaps. The cabling stayed in place and there were no resets or flash writes after the cold boot. I excluded one interrupted capture. The counters cover QSFP1 → QSFP2.

| Window | Corrected / total codewords | Fraction corrected | Uncorrectable | CH1 symbol errors |
|---|---:|---:|---:|---:|
| 60.004 s | 572,434,040 / 1,171,990,227 | 48.84% | 0 | 680,616,022 |
| 60.002 s | 525,074,643 / 1,171,950,911 | 44.80% | 0 | 610,315,278 |
| 60.016 s | 370,478,084 / 1,172,185,805 | 31.61% | 0 | Not reported |
| 60.013 s | 258,633,904 / 1,172,164,470 | 22.06% | 0 | 270,866,768 |

Both receivers remained locked throughout the first three captures, with 61/61 samples locked on each port in each of the first two. Errors remained concentrated on QSFP2 RX CH1. Neither direction recorded uncorrectable codewords, and the reverse direction recorded no corrections.

About 30 minutes after the cold boot, the fourth capture showed **22.06%** corrected codewords without intervention. All 270,866,768 symbol errors were on QSFP2 RX CH1. The other three lanes and the reverse direction showed no new errors.

The corrected count increased in all 60 intervals of each of the four captures. The increments rule out a stale count left over from startup. The percentages measure the fraction of codewords corrected, not BER.

During the first two captures, VCCINT ranged from 0.847 to 0.850 V and die temperature from 55.2 to 57.9 °C. A second Windows check showed both links still at Gen3 x8 with no WHEA events.

**Flash boot, PCIe enumeration and exit from low-power mode passed. Optical link quality failed.** No test traffic was sent during any of the four captures. These measurements do not distinguish a module fault from a cable or receiver fault.

### Comparing the two D8S2 startup traces

The host stayed up for the first FPGA reload. The second trace came from a full power cycle. All 71 requests to the board controller matched byte for byte. After excluding the unsolicited startup message, only four of the 71 replies differed, all in temperature or voltage readings.

I used the known wait intervals to unwrap the GPR2 timestamps. The table gives the time of each request to leave low-power mode relative to the first command.

| D8S2 startup | QSFP2 | QSFP1 |
|---|---:|---:|
| FPGA reload with host running | 8.285 s | 19.642 s |
| Full power cycle | 8.286 s | 19.650 s |

The requests differed in timing by just 1 ms on QSFP2 and 8 ms on QSFP1. The traces tell us neither how long power had been present before the first command nor when each module became ready.

CMAC startup does not wait for both modules to become ready. While the receiver stays aligned, a high correction count alone does not trigger a receiver restart. The modules also started at different temperatures across the two runs. Startup order, receiver adaptation and initial temperature all warrant separate tests. None has been established as the cause of the CH1 errors.

One experiment would be to wait until both modules are ready, then restart only the QSFP2 receive path after a delay and compare correction rates. D8S2 has no external trigger for that operation. This experiment has not been run.

For comparison, the original [D8 endurance run](../../d8/results/endurance_verified.txt) on the standalone carrier recorded 5.5 billion frames per direction with zero corrected or uncorrectable FEC codewords. The design, platform and traffic conditions differed from the D8S2 idle captures.

<a id="d8s3"></a>

## D8S3 · One RX reset request on QSFP2

The fraction of corrected codewords fell from 48.84% to 22.06% across four D8S2 captures without intervention. A lower count after a restart alone would therefore tell us little about the effect of the restart. D8S3 takes a baseline on the same boot before restarting the receiver, so the comparison includes a full minute on either side of the restart.

The two independent Gen4 x8 QDMA configurations, CMACs, board controller commands and VIO layout carry over from D8S2. The restart covers all four GTM RX lanes on QSFP2, even though the errors were concentrated on CH1. It does not directly reset PCIe or TX. The peer may briefly report a fault.

| Phase | Conditions and action | Observations |
|---|---|---|
| Baseline | Wait for both cages to pass the controller checks and both ports to hold lock for 2 s. Observe 60 s at idle. | Save snapshots A and B at the start and end. |
| Restart | With DMA and self-test idle, assert the RX restart request once for 16 cycles at 125 MHz. | Check for the RX reset response and reacquisition of lock. |
| After restart | Wait for 2 s of stable lock, then observe another 60 s at idle. | Save snapshots C and D at the start and end. |

Compare B − A with D − C. Keeping all four snapshots avoids counting across the reset, which could clear a counter and make the error rate appear to drop to zero.

Offline source checks passed. XSim passed 13 receiver-control scenarios, and the replay of 70 board controller transactions passed. All 88 physical pin checks passed after project generation.

### D8S3 synthesis and counter readback

Vivado completed top-level `synth_design` with no errors or critical warnings. IP loading and checks are still in progress. A comparison against the D8S2 (P11) XCI files showed no changes across 841 parameters per QDMA instance or 85 per CMAC. Both QDMAs remain configured for Gen4 x8 (16 GT/s per lane).

The 32-bit codeword counters wrapped twice during the five-minute D8S2 capture. To exercise that boundary in simulation, I drove the actual D8S3 RTL with synthetic counters that rolled over at 2³². The test followed the snapshots through the clock-domain handshake and two 48-word AXI reads with backpressure. Python verified the readback against the expected values.

The board was running D8S2 during this test. This simulation checks the measurement path. It gives no hardware result for the effect of an RX restart on CH1.

### Reproducing the experiment

The [D8S3 overlay and testbenches](../../d8s3/README_EN.md) include a synthetic UART peer. It answers the first ID query with an invalid ID, then returns a valid one on retry. This exercises the readiness gate without distributing board captures. The RX controller, AXI readback and UART tests all passed in XSim.

Vivado hit an access violation while reading IP constraints after synthesis. After verifying the checkpoint hash, a fresh Vivado process linked the same netlist. Both host QDMAs and both CMACs survived synthesis. Only logical port 0 (QSFP2) has the RX snapshot block. The [public build](../../d8s3/README_EN.md#build-a-bitstream) now starts a new process for this step.

### D8S3 placement

The lab run reused about 99.4% of the cell placements from the routed D8S2 checkpoint. All external ports matched. Estimated WNS after placement was **+0.019 ns**. The public flow places the design from scratch and needs no reference checkpoint.

Vivado flagged two clock routing trees during incremental reuse. To check the final routes, I reopened `routed.dcp` in a fresh Vivado process.

### D8S3 post-route timing

All 511,410 routable nets were fully routed with zero routing errors. The first post-route timing report matched the placement estimate for setup. Hold slack was much tighter.

| Check | Worst slack | Total negative slack |
| --- | ---: | ---: |
| Setup | WNS +0.019 ns | TNS 0 ns |
| Hold | WHS +0.001 ns | THS 0 ns |

Each host endpoint uses a separate Gen4 x8 PCIe block and eight GTY lanes. Apart from feedback to the pulse register itself, the new reset pulse drives only the RX reset synchronizer on logical port 0 (QSFP2). The external datapath reset inputs for both transmitters and the QSFP1 receiver are tied low. There is no direct connection to PCIe.

The worst slack across 247 snapshot paths between clock domains was +2.287 ns. The CDC report flagged the same 18 critical destinations as D8S2. The routed netlist tells us where the pulse goes. Testing its effect on CH1 required a board run.

### Rechecking the routed checkpoint

The second timing run reproduced WNS +0.019 ns and WHS +0.001 ns, with TNS and THS both zero. All 10,555 clock nets reported `ROUTED`. Both MACs passed the minimum and maximum delay checks at the inputs and outputs of their RX and TX paths. That resolves the two clock routing concerns from incremental reuse.

All 371 paths flagged by TIMING-16 matched individual paths in the independent timing report. The table gives the minimum slack for each QDMA group.

| QDMA | Minimum slack |
| --- | ---: |
| Host 0 | +0.356 ns |
| Host 1 | +0.310 ns |
| Onboard | +0.191 ns |

### D8S3 build and image verification

The bitstream, LTX probes and SPI x4 MCS file passed both the packaging checks and an independent verification pass. The configuration payload extracted from the MCS matched the bitstream payload byte for byte.

The D8S3 candidate and D8S2 recovery image were assembled locally from an existing 40 MiB D8S2 readback. Verification covered both images through the end of the last sector.

### Checking D8S2 before the upgrade

Both host endpoints negotiated Gen3 x8. Both links were up and idle on three consecutive checks. The module initialization record matched the baseline from the same boot. VCCINT ranged from 0.847 to 0.850 V.

A fresh backup of the first 40 MiB of FPGA configuration flash matched the archived D8S2 contents byte for byte. Separate reads of the first 4 KiB and the last sector in the update range also matched.

### D8S3 flash programming and independent readback

Vivado erased, programmed and verified 567 sectors of 64 KiB each in the FPGA boot region over SPI x4. The operation took 11 minutes 35 seconds.

A separate read of the first 40 MiB matched the D8S3 payload byte for byte over the first 37,129,784 bytes. The remaining 4,813,256 bytes matched the pre-update backup, including the unused tail of the last rewritten sector.

The host stayed up throughout the update. Windows logged no new WHEA events or bug checks. The JTAG session ended without forcing an FPGA reload.

<a id="d8s3-restart"></a>

### D8S3 boots from flash and CH1 stays quiet

The host restarted without a separate FPGA reload. AC removal was not confirmed. Two reads returned `DONE=1`, `EOS=1`, `BOOT_STATUS=1` and `USERCODE=0x44385333`. Windows enumerated both endpoints at Gen3 x8. The read-only diagnostic driver worked on both, and both QSFP28 modules left low-power mode automatically.

The controller reached `phase=10` after issuing one QSFP2 RX restart request. It saw RX reset, no TX reset and an estimated 2 ms to regain lock.

| Idle window | Receiver | Codeword delta | Corrected | Uncorrectable | Symbol errors across four lanes |
| --- | --- | ---: | ---: | ---: | ---: |
| 60 s before request | QSFP2 | 1,171,875,000 | 0 | 0 | 0 |
| 60 s after relock | QSFP2 | 1,171,875,000 | 0 | 0 | 0 |
| Separate 300 s check | QSFP2 | 5,859,695,703 | 0 | 0 | 0 |
| Same 300 s check | QSFP1 | 5,859,675,197 | 0 | 0 | 0 |

Both receivers held lock at all 301 samples in the five-minute check. No test traffic was sent. The two QSFP2 windows returned **`BOTH_CLEAN`**. CH1 showed no errors before the request, so this run gives no evidence that the reset cleared the fault.

### Reading the reset count

All five offline readback tests passed. They covered slow module initialization, loss of lock, counter changes across windows, unexpected modes or lane mappings, and sticky flags left over from earlier events.

One request from the controller can still lead to more than one RX restart. The CMAC watchdog may retry after 750 ms. The decoder flags that possibility, but the controller only counts its own request.

<a id="bar2-s3"></a>

### Reading both BAR2 windows under Windows

Both host links negotiated Gen3 x8 and both optical ports reported ready. The 0.8 diagnostic driver returned two valid 45-word BAR2 snapshots from PF0 on each endpoint. PORT1 mapped to QSFP1 and PORT0 to QSFP2. Both snapshot sequence numbers advanced by 11. Both ports returned status `0x82`, CMAC state `0xF183` and lane map `0xD8`.

The queues stayed disabled. No DMA transfers took place. With both host links up, the FPGA inhibits the onboard packet test. The earlier line-rate run used a standalone carrier. For the RX restart counters, use the [JTAG reader](../../d8s3/README_EN.md#readback).

### Queue 0 on two independent endpoints

Both host endpoints expose PF0, and each starts at QID 0. A queue number alone cannot identify the port. The software model keeps a separate PF0/QID0 context for each endpoint.

The CPU model covers QDMA BAR0 discovery and queue behavior. The offline suite includes 15,195 first-packet checks and 703 fault-injection cases for the two-port handshake. On the card, the queues remained idle. The first host DMA transfer and its completion are still untested.

<a id="bar0-s3"></a>

### D8S3 · Reading BAR0 on both endpoints

A user-space probe read 58 words from BAR0 on each endpoint. The two sets matched word for word.

| Field | PF0 on each endpoint |
| --- | ---: |
| Version | `0x01200000` |
| Queue count | 512 |
| Initial ring size register | 511 |
| Initial C2H buffer size register | 0 |

The Xilinx driver used for the comparison identifies this version as **EQDMA Soft**. In particular, the C2H buffer size register reads zero at startup. The old QDMA settings cannot be used unchanged when bringing up these queues. These reads did not transfer data to or from host memory.

### D8S3 · BAR0 write and restore test

The Windows user-space test used driver 0.8.3.0 and touched only three entries at the ends of the BAR0 tables on each PF0. Each write was read back immediately. Both endpoints followed the same sequence, with the original values restored in reverse order.

| BAR0 offset | Original | Read after write | Restored |
| --- | ---: | ---: | ---: |
| `0x23C` | 511 | 257 | 511 |
| `0x240` | 511 | 513 | 511 |
| `0xAEC` | 0 | 2048 | 0 |

A separate read of 58 words per endpoint matched all 116 pre-test values. Both links remained at Gen3 x8. Windows logged no WHEA events during this boot.

The test submitted no queue work, transferred no data to or from host memory and sent no traffic. The host stayed up and flash was untouched. The KMDF checks ran offline. The WDF test package was built but has not been installed.

### D8S4 · Queue shutdown

The new shutdown sequence sends a 64-byte marker in one beat and checks both completion (CMPT) and queue status (QSTS) before declaring the queue stopped.

XSim passed on both datapaths with backpressure, error responses, timeouts and ID wraparound. Both C2H marker controllers passed simulation. D8S4 passed synthesis while the card continued to run D8S3.

### First-frame replay with EQDMA register values from the card

With the table entries restored, the read-only UMDF driver (0.8.4.0) sampled 95 EQDMA registers per endpoint. Every value matched across the two endpoints. Windows reported no PnP errors.

The CPU model posted 256 receive descriptors per endpoint, sent one simulated frame each way and checked that shutdown waited for both queues to drain. All 76 checks passed across 46 EQDMA scenarios. On the card, the driver has yet to program DMA addresses or queue contexts or ring a doorbell. Host DMA and throughput tests are still ahead.

### D8S4 · Running the Windows frame tests against the RTL

XSim ran both packet adapters on asynchronous clocks, with a link model connecting their CMAC interfaces. The same Windows C code generated the test frames and checked the returned frames and completions. Each direction carried 255 frames of 64 bytes each. All 510 frames and 510 completions matched, and the checker rejected all 1,530 malformed samples.

The testbench staggered the two marker responses during queue shutdown. In the test vectors, each port used marker ID 256 after its 255 data frames. The QDMA cores, optical link, completion color bits and QSTS responses were all modeled.

The KMDF 0.9.4 dry run covered allocation, descriptor handling and cleanup. The package built offline and passed the API and INF checks along with 1,280 CPU tests. That test ran without installing the package or issuing DMA transfers on the card.

### D8S4 · Per-port drain logic and the EQDMA completion context

After `link_design` completed, the pre-optimization netlist showed a separate C2H drain controller for each port and a PF0 on each host endpoint. This check required no FPGA reconfiguration or flash write.

A new EQDMA 5 model variant follows the Xilinx Linux receive queue implementation for the completion context direction bit (`CMPT W4[18]`) while retaining polling on Windows. When the model dropped the bit on readback, neither endpoint rang its doorbell. The standalone encoder passed 24 CPU test vectors, and all 76 integration replays passed.

This combination still needs a host DMA test on the card. The replay provides no evidence linking the direction bit to the earlier Windows crash.

<a id="d8s4-route"></a>

### D8S4 · One picosecond of hold slack after routing

The router reported 512,851 routed nets. Reopening the checkpoint for an independent check showed zero routing errors. Across the full design, WNS was **+0.019 ns**, WHS **+0.001 ns** and worst pulse width slack **0.000 ns**.

The two new drain controllers had considerably more hold margin. Each uses 43 flip-flops clocked by its own endpoint’s 250 MHz stream clock.

| Drain controller | Worst setup slack | Worst hold slack |
|---|---:|---:|
| First | +0.352 ns | +0.059 ns |
| Second | +0.236 ns | +0.056 ns |

Three warnings flagged incomplete placement references for global clocks. All 70 final clock definitions matched D8S3 and all 10,579 clock net records showed `ROUTED`. The same 18 destinations still carry critical CDC findings. The RX reset request still reaches only QSFP2. All 247 snapshot paths met timing.

### D8S4 · QDMA timing review and bitstream verification

All 371 QDMA paths passed the independent check. The minimum slack within that set was +0.191 ns. Worst setup slack across the full design remained +0.019 ns.

The offline build finished with verified BIT, LTX and SPI x4 MCS files. All 37,140,884 bytes of configuration data extracted from the MCS matched the BIT payload. The D8S3 rollback files remain local.

<a id="d8s4-preflight"></a>

### A one-minute idle baseline before the D8S4 upgrade

With D8S3 still on the card, both PCIe links negotiated Gen3 x8. Windows used the read-only 0.8.4.0 driver for register capture. Both optical receivers stayed locked for 60 seconds with no test frames sent. Neither port recorded any new corrected or uncorrectable FEC codewords or symbol errors on any lane.

The read-only UMDF 0.8.5 candidate for D8S4 built successfully and passed offline fault injection tests. Its read set covers 95 BAR0 entries and 45 BAR2 entries per endpoint. The KMDF 0.9.4 candidate only exercises buffer management. Neither candidate has been installed. Host memory DMA remains untested.

Offline checks passed for both the D8S4 flash sectors and the D8S3 recovery package.

<a id="d8s4-flash"></a>

### D8S4 · Verifying the first 40 MiB of FPGA configuration flash

Before programming, the first 40 MiB matched the previous D8S3 post-write readback byte for byte. A separate D8S3 rollback package covers complete sectors.

The SPI x4 update covered the first 567 sectors of 64 KiB each. The 37,140,884-byte configuration payload left 18,028 bytes at the end of the last sector, which retained their original contents. After Vivado reported a successful Program/Verify, an independent 40 MiB readback matched the expected contents byte for byte. All 4,802,156 bytes following the payload in that range were unchanged, including the tail of the last sector.

The host stayed up throughout programming and logged no new WHEA events. The programming session is closed.

<a id="d8s4-boot"></a>

### D8S4 · First boot from flash after host shutdown

D8S4 loaded automatically when the host powered back on. The checks were read-only. Both the initial and final reads returned `USERCODE=0x44385334`, `DONE=1` and `EOS=1`. VCCINT measured 0.850 V. Windows enumerated two independent endpoints, each at Gen3 x8.

Windows crashed once during startup with stop code `0x50`, before the driver change. The cause remains unknown. Successful enumeration afterwards leaves host stability an open question.

Both modules were detected with `LPMode=0`. Each receiver held lock on all 61 samples over 60 seconds at idle. Neither port recorded additional corrected or uncorrectable FEC codewords, lane symbol errors or FCS errors. **The QSFP1 uncorrectable codeword counter read 3 at both ends of the window.** The samples do not establish when those errors occurred.

<a id="d8s4-umdf"></a>

### D8S4 · Reading BAR0 and BAR2 from Windows

After saving a local copy of 0.8.4, I installed the read-only UMDF 0.8.5.0 diagnostic driver on both `10EE:9048` endpoints. Each PF0 had its own Gen3 x8 link and Windows reported problem code 0 for both. No WHEA events or crashes occurred during installation. The earlier `0x50` crash predates the driver change and remains unexplained.

Windows captured two snapshots 8.390 seconds apart. All 95 BAR0 entries per endpoint matched the initial values measured on D8S3. Both 45-entry BAR2 records passed validation. Each endpoint returned the D8S4 identifier `0x44385334` at `BAR2 + 0x5038`. Both ports reported CMAC flags `0xF183` and lane map `0xD8`.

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

The CPU copied one 64-byte frame from each endpoint’s TX buffer to the other’s RX buffer. Both payloads matched, and the driver released the resources in reverse allocation order. The hardware never received the buffer addresses. FPGA DMA stayed disabled and host throughput remains unmeasured.

<a id="d8s4-first-dma"></a>

### D8S4 · First hardware DMA frames in both directions, stopped before ACK

With KMDF 0.9.5, both endpoints negotiated Gen3 x8 and Windows reported problem code 0 on each. Hardware DMA transferred one 64-byte frame in each direction. Each receive buffer matched the frame sent by the opposite endpoint byte for byte.

Both endpoints reported `H2C CIDX=1` and `C2H CQ PIDX=1`. TX, RX and good frame counts each advanced by one on both ports. Neither port recorded new corrected or uncorrectable FEC codewords, FCS errors or symbol errors.

**Both frames passed verification, but the full test failed.** The pre-ACK check on PORT0 found a mismatch in completion context word W4. The actual value was not captured, so the differing bits are unknown. The test stopped before completing the ACK, marker drain or cleanup. Both mappings were retained. No further work was submitted or retried.

<a id="d8s4-idle-recheck"></a>

### D8S4 · Two idle checks after restart, QSFP1 still under review

KMDF 0.9.5.0 loaded on both endpoints after the restart. Windows reported problem code 0 on each. Both PCIe links were up at Gen3 x8, with the host datapaths disabled again.

The first QSFP1 sample already showed a prior loss of lock, 4,009 corrected codewords and 15 uncorrectable codewords. In each of two separate 60-second idle windows, both receivers held lock on all 61 samples. Neither port recorded any additional corrected or uncorrectable codewords, symbol errors or FCS errors.

The samples cannot date the earlier loss of lock or errors, so QSFP1 remains flagged `REVIEW_REQUIRED`. No DMA transfers were retried. The PORT0 pre-ACK W4 mismatch remains unexplained and marker drain is still unverified.

## Next steps

Resolve the W4 mismatch and verify acknowledgement, queue drain and resource release before testing sustained traffic on both ports. The FPGA has a dedicated PCIe x8 link reserved for the onboard Arm processor, separate from the two host links. Arm development has yet to start and will follow the dual-port and driver work.
