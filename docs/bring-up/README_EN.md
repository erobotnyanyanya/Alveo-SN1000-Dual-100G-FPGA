# SN1000 Bring-Up Notes · When DS12 Goes Out and VCCINT Stays at 0.72 V

**[中文说明 →](README.md)** · [Project home](../../README_EN.md) · [Development log](../development/README_EN.md) · [D8 baseline](../../d8/README_EN.md) · [Implementation report](../../d8/results/implementation.txt)

> **Measure `VCCINT` before loading D8.** Every timing sign-off report and hardware stress test for [`D8`](../../d8/README_EN.md) targets the **`0.85 V`** operating point. If `VCCINT` reads near `0.72 V`—or if telemetry cannot be verified—leave the experimental bitstream unloaded and hold off on host DMA and dual-port traffic tests. Vivado provides a `0.72 V` timing model for this silicon, but the routed `D8` netlist has never been signed off at `0.72 V`.

## DS12 Went Out, and Ten Consecutive Reads Still Returned 0.721 V

When I first powered up this SN1022 PQ in November 2026, the FPGA core rail (`VCCINT`) measured `0.85 V`. Moving the card back into a Windows host in December brought `DONE` high and enumerated cleanly on PCIe, yet `VCCINT` sat at `0.72 V`.

Relying on board LEDs and PCIe enumeration would have hidden the problem completely. On the afternoon of 13 December (`13:37` JST), `VCCINT` read `0.721 V` while the yellow `DS12` LED was lit. I watched `DS12` extinguish at `13:56` and immediately polled `VCCINT` ten times in a row—**all ten readings still came back at `0.721 V`**.

The table below collects discrete measurements from this single board across the Windows host and a standalone PCIe carrier (all timestamps are 2026 Japan Standard Time; exact rail transitions between polls were not captured):

| Timestamp (2026 JST) | Setup or event | Measured observation |
|---|---|---|
| Nov 22, 23:10 | JTAG poll with `DONE=0` | 10 readings at `0.850–0.853 V` |
| Dec 12, 22:41 | Earlier OpenNIC image, `DONE=1` | 5 readings at `0.718 V` and 5 at `0.721 V` |
| Dec 12, 23:10 & 23:18 | Host booted into Windows after pulling and restoring AC power | 6 readings at `0.71947–0.72038 V` |
| Dec 13, 04:25 | Standalone carrier running `SCW1` diagnostic | SysMon ~`0.850 V`; board controller reported `850 mV` in `30/30` frames |
| Dec 13, 06:14 | Faulty controller telemetry window | All-zero fields across `347` frames; excluded as invalid telemetry |
| Dec 13, 13:37 → 13:56 | Yellow `DS12` LED transitioned from on to off | `0.721 V` before LED went out; 10 consecutive readings of `0.721 V` afterwards |
| Dec 13, 14:03–14:07 | Controller temperature, current, and voltage telemetry resumed | SysMon `0.718–0.721 V`; board controller reported `720 mV` in `501/501` valid frames |
| Dec 13, 14:36 & 14:40 | Two checks ~4 minutes apart after restarting the card on the carrier | 19 readings of `0.850 V` and 1 reading of `0.853 V` |
| Dec 15 | `D8` standalone one-hour dual-100GbE endurance run | [725 sample sets](../../d8/results/endurance_verified.txt) holding at `0.847–0.853 V` |

Disconnecting host AC power on 12 December failed to clear the `0.72 V` state, whereas a single card restart on the standalone carrier the next afternoon returned the rail to `0.85 V` without touching the voltage regulator, board-controller firmware, or FPGA configuration flash. Both `0.72 V` and `0.85 V` states have appeared on the standalone carrier as well, and restarting the card does not reproduce the transition on demand; **the exact condition that selects `0.72 V` vs. `0.85 V` remains unknown**.

## Cross-Checking SysMon Against the Board Controller

Three checks narrowed the problem from a potential software readout bug to early board power-up sequencing:

1. **Two software paths, one die sensor—confirmed by a second independent sensor**: Polling over Windows PCIe MMIO and polling over JTAG both read the same on-die FPGA `SysMon` block; they cross-check register transport, not the sensor itself. Independent confirmation came after `14:03` when the board management controller returned **`501` checksum-verified telemetry frames** reporting `720 mV`, matching `SysMon`'s `0.718–0.721 V` readings on the same boot. The earlier `06:14` burst of **`347` all-zero frames** reported zeros across temperature and current as well, so that window was quarantined as a communication glitch rather than a dead rail.
2. **Loading the FPGA diagnostic image did not shift the rail**: Across both the `0.72 V` session and the `0.85 V` session, `VCCINT` stayed in its initial band before and after configuring the `SCW1` diagnostic bitstream. The first five UART management queries sent to the controller matched byte for byte between the two runs, yet the very first valid voltage reply already differed (`720 mV` vs. `850 mV`), placing the divergence earlier in power-up.
3. **Decoupled timestamps across startup events**: Lining up the 13 December timeline shows three separate events: `DS12` went out at `13:56`, controller telemetry recovered at `14:03` with `VCCINT` still at `0.72 V`, and `0.85 V` returned only at `14:36` after a full card restart. Steady-state readings on both `12 V` input rails sat near `12 V` in both voltage states. What is still missing is a single time-aligned capture from cold power-off through boot completion to separate auxiliary-power detection, debug-adapter attachment, and controller initialization.

## Rechecking timing on the same routed design at 0.85 V and 0.72 V

To quantify how badly an `0.85 V` route degrades if operated at `0.72 V`, I opened **one identical routed checkpoint (DCP) from an earlier OpenNIC build** in Vivado 2026.2 and ran static timing analysis twice—changing only the device voltage model while leaving placement, routing, and physical card power untouched:

| Device timing model | Worst setup slack (WNS) | Failing setup endpoints | Worst hold slack (WHS) | Failing hold endpoints |
|---|---:|---:|---:|---:|
| `-2L` (`0.850 V`) | `+0.009 ns` | `0` | `+0.006 ns` | `0` |
| `-2LV` (`0.720 V`) | `−1.765 ns` | `22,097` | `−0.174 ns` | `301` |

Opening the older checkpoint in a different Vivado release produced bus-skew constraint warnings, so the table covers setup and hold only. **The 22,097 failing setup endpoints belong to the earlier OpenNIC experiment. D8 has no timing sign-off at 0.72 V.** The [D8 R4 report](../../d8/results/implementation.txt) gives +0.023 ns setup slack and +0.004 ns hold slack at 0.85 V, with 18 Critical CDC findings still open. Those numbers cannot predict slack at 0.72 V.

Watch part-number suffixes when porting U45N / SN1000 designs: [AMD UG1636 for the U45N](https://docs.amd.com/r/en-US/ug1636-alveo-u45n/XDC-Based-Flow) specifies `-2LV`, whereas [`D8`'s board script `au45n.tcl`](../../d8/p9/script/board_settings/au45n.tcl) targets `-2L`. **Changing the part string in Vivado only swaps the STA timing model; it never alters hardware rail voltage on the card.** Supporting `0.72 V` operation intentionally would require verifying device grade eligibility first, then re-implementing and signing off timing, CDC, bus skew, and board behavior under `-2LV`.

## Triage Sequence on Future Power Cycles

| Observed state | Immediate next step |
|---|---|
| Only LED state, `DONE=1`, or OS PCIe enumeration is visible | Log timestamped `VCCINT` and configuration status *before* loading an experimental bitstream; sample both early after cold boot and once the OS settles. |
| Controller telemetry returns all zeros, times out, or disagrees with `SysMon` | Halt load tests immediately. Audit sensor source, frame checksums, and timestamps; quarantine zeroed telemetry windows rather than treating `0` as true rail voltage. |
| Both `SysMon` and controller telemetry hold steady near `0.72 V` | Preserve the exact hardware state. Record card revision, controller firmware version, host/carrier setup, AUX power, and debug cable state; run only diagnostics qualified for `0.72 V`. |
| A card restart brings `VCCINT` back to ~`0.85 V` | Take two spaced readings to confirm steady state, then run two independent cold boots with identical cabling—logging early-boot and post-OS rails—before resuming stress tests. |
| Controller voltage target disagrees with measured rail voltage | Inspect physical rail delivery, regulator feedback, fault flags, and measurement points; do not attempt to overwrite voltage targets blindly. |

For the next capture, keep the carrier, power connections and FPGA image fixed. Change one variable at a time. Disconnect power before changing debug cables as described in [UG1538](https://docs.amd.com/r/en-US/ug1538-alveo-debug/Connecting-the-Debug-Module). A power-management bus trace aligned with rail measurements could distinguish a 720 mV request from a skipped write or a rail that failed to follow its setpoint. A missing transaction could also mean the capture started too late.

## What the controller firmware comparison showed

**I have never flashed or modified the board management controller firmware on this card.** Every flash write in `D8` and its follow-up overlays targeted **FPGA configuration flash** exclusively, and the `40 MiB` pre-write backup covers only that FPGA configuration region—**it cannot restore board-controller firmware or board-specific configuration data**.

Offline, I inspected two historical `SN1022` `1.1.1.1021` release bundles (one for Gen3 x16 and one for single Gen4 x8). Their board-controller application payloads matched byte for byte at version `3.0.10.1000`. By comparison, my card initially reported short version `3.0.5`, which a subsequent [`D8S1` query](../../d8s1/README_EN.md) resolved to full version **`3.0.5.1000`**. While archive checksums on the historical bundles verified, vendor cryptographic authentication and hardware-revision compatibility with this specific board remain unverified.

Inspecting that historical release code shows startup branches keyed on board identity and stored configuration that can select `720 mV`, select `850 mV`, or skip writing the target altogether, alongside query paths that return derived values. Because those leads come from a different firmware revision, which branch `3.0.5.1000` actually executes on this card is unknown—**and there is no evidence that flashing `3.0.10.1000` would lock `VCCINT` to `850 mV`**. Furthermore, the instantaneous `VCCINT` register documented in [AMD PG348](https://docs.amd.com/r/en-US/pg348-cms-subsystem/Register-Space) is read-only telemetry, not a voltage control knob.

The controller stays as it is for now. If 0.72 V recurs, check the configuration and startup sequence first. Four questions remain before an update would make sense.

1. **Confirm vendor applicability**: Match the exact card part number, PCB hardware revision, full `3.0.5.1000` controller lineage, and valid rail ratings against official maintenance documentation, checking for lost configuration or skipped startup writes first.
2. **Guarantee an independent rollback path**: Back up existing controller firmware, configuration tables, and per-board calibration data separately and verify a working recovery channel before writing anything; stay strictly read-only if rollback is uncertain.
3. **Audit bundle update scope**: Historical `1.1.1.1021` release notes describe full-bundle updates via the Linux `sfc` driver (`devlink` / `ethtool`) packaging network-management firmware, two FPGA stages, and a UEFI driver together. Determine whether standalone controller maintenance is even supported and what existing flash partitions a bundle update would overwrite. Archived bundles are used strictly for offline study.
4. **Require repeatable cold-boot proof**: Because an un-flashed restart has already recovered `0.85 V` once by chance, a single `0.85 V` boot after an update proves nothing. Any future recoverable update would need back-to-back voltage traces across at least two independent cold boots under identical wiring, followed by telemetry, module state, PCIe enumeration, and short-frame checks before resuming endurance loads.

## Four Other Misleading Hardware Readings

Alongside `DS12` going out at `0.721 V`, four other single-metric checks proved misleading during bring-up unless paired with lower-level counters:

- **100% clean packet payloads can mask heavy RS-FEC symbol correction**: During [`OPT5`](../development/README_EN.md), all `2,048` frames per direction passed payload and MAC FCS checks with zero errors while a single optical lane accumulated nearly two million symbol errors in 30 seconds—repaired silently by RS-FEC ahead of the MAC. Optical health checks now log per-lane symbol deltas, corrected/uncorrectable FEC codewords, FCS, and payload checks together.
- **Active 322 MHz CMAC clocks can coexist with dead optical receivers**: Across a [30-second Windows capture](../../d8/results/host-optics.txt), both CMAC clocks ran steadily near `322 MHz` with zero PCS block lock and zero FEC alignment; a [follow-up `D8S1` controller query](../../d8s1/README_EN.md) revealed `LPMode` asserted high on both cages. Always log module presence, reset, and `LPMode` alongside PCS and FEC flags.
- **Enumerating two PCIe endpoints does not confirm target link speed**: Splitting the x16 slot in [`D8`](../pcie/README_EN.md) brought up two independent devices in Windows, but both links negotiated **Gen3 x8** on the test machine. Device count confirms `x8+x8` bifurcation; actual bandwidth still requires checking negotiated link speed and measuring host DMA.
- **One hour at 100 Gb/s wraps a 32-bit frame counter**: When auditing the [`725` archived sample sets](../../d8/results/counters.txt), track counter bit widths explicitly (`33-bit` test generator vs. `32-bit` MAC counters) and reconcile totals only after stopping transmitters and draining pipelines; subtracting two live counters mid-run also picks up sequential JTAG polling skew between ports.
