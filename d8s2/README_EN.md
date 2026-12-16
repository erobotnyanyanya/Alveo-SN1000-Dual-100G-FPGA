# D8S2 / P11 · Automatic QSFP28 Power-Up Initialization Experiment

**[中文说明 →](README.md)** · 16 December 2026 · [Project home](../README_EN.md) · [D8 baseline](../d8/README_EN.md) · [D8S1 diagnostics](../d8s1/README_EN.md) · [Board bring-up](../docs/bring-up/README_EN.md) · [Development log](../docs/development/README_EN.md) · [Next: D8S3](../d8s3/README_EN.md)

[D8S1](../d8s1/README_EN.md) found both modules present and out of reset after the host restarted. Both `LPMode` pins were high and neither receiver had PCS block lock. D8S2 adds a 50 MHz sequencer that checks each module at startup, lowers `LPMode` through the board controller and reads the pins back.

Both ports locked with the same D8S2 image. The difference showed up in the RS-FEC counters.

- **In-place FPGA reload from flash (host running)**: Both cages stepped `LPMode` low (`0x9C → 0x99`) and both 100GbE receivers locked. Across separate `60-second` and `300-second` idle captures, corrected RS-FEC codewords, uncorrectable codewords, and per-lane symbol error deltas stayed at `0` on both ports.
- **Full AC power cycle (cold boot)**: `D8S2` booted automatically from flash, Windows enumerated both PCIe endpoints at Gen3 x8, `LPMode` cleared to `0` on both modules, and both receivers held lock—yet the `QSFP1 → QSFP2` direction logged heavy, continuous RS-FEC corrections isolated to **`QSFP2` RX `CH1`**. Across four spaced idle captures on that single cold boot with zero intervention, the fraction of corrected codewords drifted from **`48.84%`** down to **`44.80%`, `31.61%`, and `22.06%`** (codeword fractions, not BER. Uncorrectable codewords remained `0` in both directions).

## What changed in P11

Out of `232` inputs in the full local `P9` build manifest, `230` remain untouched (`100` inputs appear in the trimmed public [`D8` manifest](../d8/p9/manifest.json)). This directory publishes only the two modified source files for review—no bitstream or flash-programming scripts are distributed here, and the root repository build flow continues to target the [`D8`](../d8/README_EN.md) baseline:

- [`src/d8_management.sv`](src/d8_management.sv): Adds an autonomous 50 MHz initialization state machine, a fixed command ROM, and the read-only `GPR2` (`0x47505232`) JTAG AXI status window. On startup, the FSM queries module identity, temperature, supply voltage, power-control registers, and cage pin states over UART before issuing masked writes to deassert `LPMode` and reading the pins back. Control writes originate exclusively inside this FPGA state machine. GPR2 only exposes readback data. Both host PCIe x8 endpoints and both CMAC datapaths are unchanged.
- [`script/n6_config.tcl`](script/n6_config.tcl): Sets the JTAG `USERCODE` to `0x44385332` (verified across consecutive hardware readbacks after both reload and cold boot).

The Vivado project retains two `QDMA 5.1` cores and two `CMAC 3.1` cores and passes all `88` physical pin and package checks. Each independent PCIe endpoint exposes its own `PF0` with a 512-bit, 250 MHz AXI-Stream datapath and a 16 MiB `BAR2` aperture, advertising up to **Gen4 x8** and negotiating **Gen3 x8** on this test host—matching `D8S1`.

To keep electrical control, PHY synchronization, and packet transport distinct during bring-up, each port is evaluated across three separate layers (even with clean idle lock on both ports, throughput qualification requires simultaneous bidirectional packet traffic. `D8S2` exercised idle links only, leaving packet throughput unmeasured):

| Diagnostic layer | What it establishes |
|---|---|
| `LPMode` pin readback | Confirms the board controller cleared its hardware low-power request. Actual transceiver power draw and optical launch power still require independent measurement. |
| Idle PCS lock and FEC alignment | Confirms the receiver maintains physical-layer block lock and RS-FEC alignment without test frames, and reveals underlying symbol correction rates. |
| Active traffic counters | Measures TX/RX packet and byte deltas over a timed window, unwrapping 32-bit counter rollovers before computing throughput. |

## Offline Verification and 50 MHz UART Fault-Injection Simulations

Before building a bitstream, I validated the command tables, interlocks, and counter decoders offline. The dual-endpoint optical interlock testbench passed. Five request-table test groups verified framing and bounds against `115` historical hardware captures across the two cages (`60 + 55`), all `7` `D8S1` replies, unsafe-status rejection rules, and synthetic responses. The read-only monitor passed `7` protocol-replay cases checking bidirectional word ordering and 32-bit counter wraparound.

### Initial I²C Read Failure and Retry (70-Exchange UART Simulation)

Full serial simulation drove the 50 MHz management RTL at 115200 8E1 (`434` clock cycles per UART bit) using historical board-controller replies. Inter-command wait timers were shortened to keep simulation runtime practical, so **simulated elapsed time cannot be used to estimate real hardware startup duration**.

In that run, the initial I²C module read on the first cage returned an error and succeeded on its first retry. The sequencer then completed dual-cage bring-up in **70 exchanges totaling 2,328 bytes**—including `4` masked writes—stepping simulated GPIO readback from `9C/9C` to `99/99`.

### Unacknowledged Writes Never Auto-Retry (23 Message-Level Fault Cases)

The sequencer allows up to two retries for a failed read during normal initialization. A failed write goes straight to `HALT`. If the ACK was lost, the controller may already have applied the change. Replaying the write would risk doing it twice.

Rollback follows a different path. If a read still fails after both retries and the sequencer has already lowered `LPMode` on the current cage, it checks both cages and the local pins again before attempting to restore the request. Any failure during rollback stops the sequence.

Using the exact same management RTL with faults injected at the message layer, all `23` controller fault simulations passed, covering missing write ACKs, aborting under fault flags, rejection at the second cage, and skipping redundant writes on a warm start when transceivers already report normal power mode. Passing fixed-table and synthetic fault simulations verifies the RTL state transitions, though real board-controller behavior under those fault modes remains unverified on hardware.

## Implementation and timing checks

Top-level synthesis hit `16` cached IP blocks, preserved both QDMAs and both CMACs, and estimated the new startup sequencer at `734` LUTs and `525` FFs while carrying over the same [three constraint warnings](../docs/development/README_EN.md) seen in earlier builds. Design linking, physical mapping checks, and `opt_design` passed with the new diagnostic interface clocked at `50 MHz`.

Keeping all original clock targets unrelaxed, I ran incremental implementation against the routed `D8S1` reference checkpoint. Post-placement estimated `WNS` at `+0.014 ns`, and first-pass routing reported `+0.019 ns` `WNS` and `+0.004 ns` `WHS` (`0 ns` `TNS` and `THS`). Final routing completed all `508,948` routable nets with zero routing errors:

- **Sign-off timing and DRC**: Final post-route `WNS` closed at **+0.019 ns** and `WHS` at **+0.004 ns**, with `0.000 ns` minimum pulse-width slack and `+1.066 ns` minimum bus-skew slack. DRC reported zero errors or critical warnings, and comparing against `D8S1` confirmed zero new additions beyond the existing `18` critical CDC source/destination pairs and `3` `TIMING-7` clock pairs.
- **Independent DCP audit (`35-4475`) and 371 QDMA paths**: To audit incremental global-clock guidance warning `35-4475` (alongside one TX optimization from the reference checkpoint that could not be replayed), I reopened the final DCP without cached results and checked every net from scratch. Standalone STA and DRC reproduced every margin above, so the route was accepted with the [warning `35-4475` audit](../docs/development/README_EN.md) on record. Rechecking all `371` QDMA methodology paths (`121 + 138 + 112`) against their original start pins, end pins, and clocks passed with **+0.191 ns** minimum setup slack *within that 371-path QDMA subset* (design-wide `WNS` remained `+0.019 ns`). All 70 clock definitions matched, all 10,546 global clock net records showed `ROUTED`, and the 2,323 registers affected by the missed TX optimization had positive setup and hold slack.
- **Bitstream packaging and final-sector tail preservation**: Pre-bitstream DRC logged zero errors, `Bitgen` emitted the `SPIx4` `.bit` and `.ltx` probe files, and offline checks verified `.bit`, `.ltx`, `.mcs`, and rollback-package consistency. Because flash erases operate on whole sectors while the `D8S2` bitstream ends mid-sector, the update image spans only the whole sectors required by `D8S2` and retains the original `D8S1` bytes across the unused tail of the final sector.

## Flash Programming and In-Place FPGA Reload (Before Power Cycling)

Prior to erasing flash, live checks on the running `D8S1` image confirmed both PCIe links at Gen3 x8 with normal driver status, zero WHEA events since host boot, matching `D8S1` JTAG `USERCODE`, and `VCCINT` at `0.847–0.850 V`. Dumping the first `40 MiB` of FPGA configuration flash through a temporary SPI access bridge matched the verified `D8S1` post-programming readback byte for byte—as did separate spot-reads of the first `4 KiB` and the final target sector—with no WHEA events or host reboots after bringing up the bridge.

Vivado `Program/Verify` wrote and checked `D8S2` in `11 minutes 35 seconds` (updating FPGA configuration flash only. Board-controller firmware remained untouched). An independent `40 MiB` readback matched the expected SHA-256 digest, and all `4,810,684` trailing bytes past the `D8S2` payload matched pre-update flash contents byte for byte. Host uptime did not reset, and Windows logged zero WHEA events or bug checks.

### Single JTAG FPGA Reload (`71` Hardware Exchanges)

Keeping the Windows host running, SmartLynq triggered a single FPGA reload from flash. Three consecutive JTAG status reads returned `DONE=1`, `EOS=1`, and `USERCODE=0x44385332`, with `VCCINT` at `0.847–0.850 V` and clean system logs (cold AC power-on boot and Windows PCIe re-enumeration were tested separately below).

`GPR2` confirmed clean hardware initialization in **71 controller requests** (including `4` masked writes, none repeated)—one exchange more than the 70-transaction UART simulation because on physical hardware *both* ports returned `0x05` on their initial module ID read rather than just port one, and each succeeded on a single automatic retry. Both `FTLC9559REPM` transceivers transitioned from GPIO `0x9C` to `0x99`, reporting `ModSelL=0`, `LPMode=0`, power enabled, and reset released.

### Two Separate Idle Link Captures (`60 s` and `300 s`)

Across that single FPGA reload—with no intermediate resets or register writes, and byte-identical `GPR2` startup trace readbacks—I recorded two **independent idle windows** of `60 seconds` and `300 seconds`:

| Idle window | Port | Locked samples | FEC codeword delta | Corrected / uncorrectable delta | Symbol errors per lane |
|---|---|---:|---:|---:|---:|
| First · 60 s | QSFP2 | 61/61 | 1,172,046,628 | 0 / 0 | 0 on all four |
| First · 60 s | QSFP1 | 61/61 | 1,171,888,046 | 0 / 0 | 0 on all four |
| Second · 300 s | QSFP2 | 301/301 | 5,859,591,389 | 0 / 0 | 0 on all four |
| Second · 300 s | QSFP1 | 301/301 | 5,859,454,483 | 0 / 0 | 0 on all four |

During the 300-second window, both 32-bit FEC codeword counters wrapped twice. Rather than subtracting endpoints directly and losing two full rollovers, I computed consecutive one-second deltas modulo `2³²` and summed all 300 intervals. PCIe link-up status reported healthy across all `8` polls in the 60-second run and all `32` polls per port in the 300-second run, with `VCCINT` at `0.847–0.850 V`, die temperature at `49.6–57.0 °C`, zero WHEA events, and JTAG closed cleanly afterwards. No test packets were transmitted in either capture (the earlier [one-hour line-rate test](../d8/results/endurance_verified.txt) ran on `D8`).

## Four idle captures after one AC power cycle

Next, I shut the machine completely down, cycled AC power, and booted cold without issuing any JTAG reload command. SmartLynq read `USERCODE=0x44385332`, `DONE=1`, `EOS=1`, and `BOOT_STATUS=1`, confirming automatic power-on configuration from flash. Windows enumerated two `10EE:9048` endpoints under separate PCIe root ports—both advertising Gen4 x8 and negotiating **Gen3 x8**—with read-only diagnostic driver `0.8.0.0` reporting `OK` (problem code `0`) on each. System logs noted an unexpected shutdown (`BugcheckCode=0`) from the power cut, with zero associated WHEA or BugCheck events.

In `GPR2`, the board controller opened with a 19-byte unsolicited `0x41` message. Both ports again hit `0x05` on their first module ID query, recovered on one automatic retry per port, and stepped GPIO from `0x9C` to `0x99` (`LPMode=0`).

### Initial Cold-Boot Idle Capture · `60.004 seconds`

Both optical ports reported lock on all `61/61` samples, yet `QSFP2` logged RS-FEC corrections in every single one of the 60 one-second intervals—a stark departure from both zero-error captures before the power cycle:

| Counter delta | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Corrected codewords | 572,434,040 | 0 |
| Uncorrectable codewords | 0 | 0 |
| Symbol errors | 680,616,022 | 0 |

RS-FEC corrected **`48.84%` of the `1,171,990,227` codewords** arriving at `QSFP2`. That percentage is a **corrected-codeword fraction, not a bit error rate (BER)**, and with no test frames running it provides no packet-loss measurement. All `680,616,022` symbol errors landed on `FEC lane 0`. With lane mapping fixed at `0xD8` and `D8S2`'s physical routing, that maps strictly to **`QSFP2` RX `CH1`** (whereas the earlier `OPT5` issue had affected `CH2` on the same port).

### Four Spaced Idle Captures Across One Cold Boot

Leaving the fiber, transceivers, resets, and flash image completely untouched after that single cold boot, I recorded four spaced read-only captures on `QSFP1 → QSFP2` (one interrupted capture was discarded. The fourth window was taken roughly 30 minutes after power-up):

| Window | Corrected / total codewords | Fraction corrected | Uncorrectable | CH1 symbol errors |
|---|---:|---:|---:|---:|
| 60.004 s | 572,434,040 / 1,171,990,227 | 48.84% | 0 | 680,616,022 |
| 60.002 s | 525,074,643 / 1,171,950,911 | 44.80% | 0 | 610,315,278 |
| 60.016 s | 370,478,084 / 1,172,185,805 | 31.61% | 0 | Not reported |
| 60.013 s | 258,633,904 / 1,172,164,470 | 22.06% | 0 | 270,866,768 |

Both ports held lock throughout the first three windows (`61/61` locked samples per port in each of the first two), and although total symbol errors were not exported in the third capture, errors remained confined to `QSFP2` RX `CH1`. Roughly 30 minutes after cold boot, with no reset or recabling, the corrected codeword fraction had fallen on its own to **`22.06%`**, with all `270,866,768` symbol errors still on `QSFP2` RX `CH1` and zero new errors on the other three lanes. Across all four windows, uncorrectable codeword deltas were `0` in both directions and reverse-path (`QSFP2 → QSFP1`) corrections stayed at `0`.

Despite the downward drift, corrected codeword counts incremented in all 60 one-second intervals of every capture, ruling out a stale startup residual. Again, these percentages measure corrected codeword fractions rather than BER. During the first two windows, `VCCINT` measured `0.847–0.850 V` and die temperature `55.2–57.9 °C`, while a second Windows check confirmed both PCIe links remained at Gen3 x8 with zero WHEA events. **Automatic flash boot, dual-endpoint PCIe enumeration, and `LPMode` deassertion all passed, while `QSFP1 → QSFP2` optical link quality failed**—and without active traffic or A/B hardware swaps, these idle counts alone cannot separate a transceiver quirk from the MPO cable or the GTM receiver.

## Comparing the Two Startup Traces and Moving to D8S3

Diffing the `GPR2` UART traces from the warm FPGA reload and the full cold boot showed that all `71` requests transmitted by the FPGA matched byte for byte. Excluding the board controller's unsolicited startup message, `67` of the `71` replies matched as well, with the remaining `4` differing only in module temperature and voltage telemetry. Unwrapping the `GPR2` timestamp counter from known wait intervals puts each cage's `LPMode` deassertion request at nearly identical offsets relative to the first FPGA command:

| D8S2 startup mode | QSFP2 | QSFP1 |
|---|---:|---:|
| FPGA reload with host running | 8.285 s | 19.642 s |
| Full power cycle | 8.286 s | 19.650 s |

The relative command timestamps differed by just `1 ms` on `QSFP2` and `8 ms` on `QSFP1`—**yet matching those 71 UART exchanges does not prove that end-to-end power-up timing was identical**. The `GPR2` log cannot see how long board power rails and optical modules had already been energized prior to the first FPGA command, nor does issuing an `LPMode` clear guarantee that a module's laser and CDR were ready at that instant.

In `D8S2`, CMAC reset releases without waiting for both modules to report ready, and once the receiver locks and aligns, the CMAC core does not trigger an RX retrain on its own merely because FEC correction rates are high. Initial module temperatures also differed between warm reload and cold start. None of those candidates—startup ordering, GTM receiver adaptation, or initial thermal state—has been confirmed as the root cause (the earlier [one-hour `D8` endurance run](../d8/results/endurance_verified.txt) verified 5.5 billion frames per direction with zero FEC corrections, but ran a different design on a standalone carrier under active load and cannot isolate what happened here).

Testing whether a post-initialization receiver retrain clears `CH1` requires waiting until both cages are ready and then restarting only the `QSFP2` GTM receive path. Because `D8S2` exposes no external trigger for that reset—and because the corrected codeword fraction drifted from `48.84%` to `22.06%` on its own over 30 minutes—**[`D8S3 / P12`](../d8s3/README_EN.md)** automates a single four-lane `QSFP2` GTM RX reset pulse bracketed by paired 60-second idle snapshots within the same boot (sources published under [`Apache-2.0`](../LICENSES/Apache-2.0.txt). See [`../NOTICE.md`](../NOTICE.md)).
