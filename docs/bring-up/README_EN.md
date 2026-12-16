# SN1000 bring-up notes · Tracking down a 0.72 V core rail

[中文](README.md) · [Project home](../../README_EN.md) · [Development log](../development/README_EN.md) · [D8 project](../../d8/README_EN.md) · [Implementation report](../../d8/results/implementation.txt)

**Measure VCCINT before loading D8.** The only operating point tested for this build is 0.85 V. If you see 0.72 V or can’t get a reliable reading, leave D8 unloaded and hold off on DMA and dual-port stress tests.

## DS12 went out with VCCINT still at 0.721 V

The same SN1022 PQ that measured 0.85 V in November came up at 0.72 V in December. DONE was high and Windows enumerated the card. On 13 December I watched the yellow DS12 LED go out, then took ten readings. Every one came back at **0.721 V**.

These are individual measurements on one card in 2026. All times are JST. The transitions between samples were not captured.

| Time | Setup or event | Observation |
|---|---|---|
| Nov 22, 23:10 | JTAG, DONE=0 | 10 readings at 0.850–0.853 V |
| Dec 12, 22:41 | Earlier OpenNIC image, DONE=1 | Five at 0.718 V and five at 0.721 V |
| Dec 12, 23:10 and 23:18 | Windows after removing and restoring host AC power | Six readings at 0.71947–0.72038 V |
| Dec 13, 04:25 | Standalone carrier, SCW1 diagnostic | SysMon about 0.850 V, controller reported 850 mV in 30/30 frames |
| Dec 13, 06:14 | Bad telemetry window | All-zero values in 347 frames, excluded |
| Dec 13, 13:37 to 13:56 | Yellow DS12 LED went out | 0.721 V before, ten more readings of 0.721 V afterwards |
| Dec 13, 14:03–14:07 | Temperature, current and voltage telemetry returned | SysMon 0.718–0.721 V, controller reported 720 mV in 501/501 frames |
| Dec 13, 14:36 and 14:40 | Two checks after a card restart, about four minutes apart | Nineteen readings of 0.850 V and one of 0.853 V |
| Dec 15 | D8 standalone endurance run | [725 samples](../../d8/results/endurance_verified.txt) at 0.847–0.853 V |

Removing AC power from the host on 12 December left the rail at 0.72 V. The next day, a restart on the standalone carrier brought it back to 0.85 V. I hadn’t touched the regulator, the controller firmware or the FPGA flash. I’ve seen both voltages on that carrier, and I can’t reliably reproduce the transition by restarting the card.

## Cross-checking SysMon against the controller

1. **Two access paths, one sensor.** The Windows PCIe reader and JTAG both read FPGA SysMon. They cross-check the access paths but share a sensor. The controller also returned 501 valid voltage frames reporting 720 mV. I excluded the separate all-zero telemetry window.
2. **Measure before loading the diagnostic.** In both the high and low captures, the voltage stayed in its original range across the SCW1 load. The first five management requests matched, yet the first valid voltage replies already differed. That moved the investigation earlier in startup.
3. **Line up the timestamps.** The LED going out, telemetry returning and the rail recovering happened at different times. Both 12 V inputs had similar steady-state readings. A synchronized trace from power-off through startup is still missing, so the roles of auxiliary power detection, the debug adapter and controller initialization remain unresolved.

## Timing analysis at 0.85 V and 0.72 V

To see how much the voltage choice mattered, I opened a routed checkpoint from the earlier OpenNIC build in Vivado 2026.2 and ran timing analysis twice. Only the device model changed. Both runs used the same placement and routing, and neither changed the supply voltage on the card.

| Device model | Worst setup slack | Failing setup endpoints | Worst hold slack | Failing hold endpoints |
|---|---:|---:|---:|---:|
| -2L, 0.850 V | +0.009 ns | 0 | +0.006 ns | 0 |
| -2LV, 0.720 V | −1.765 ns | 22,097 | −0.174 ns | 301 |

The older checkpoint also produced bus-skew constraint warnings when reopened across tool versions. This comparison covers setup and hold only. **The failure counts belong to the earlier design. D8 has no complete 0.72 V sign-off.** At the 0.85 V model, [D8 R4](../../d8/results/implementation.txt) had just 23 ps of setup slack and 4 ps of hold slack. The report also flags 18 Critical CDC findings for review.

[AMD UG1636 for U45N](https://docs.amd.com/r/en-US/ug1636-alveo-u45n/XDC-Based-Flow) lists -2LV. The [D8 part selection](../../d8/p9/script/board_settings/au45n.tcl) uses -2L. Changing the Vivado part selects a timing model and leaves board power untouched. A separate development path for 0.72 V would first confirm the applicable device rating, then reimplement the design and check timing, CDC, bus skew and hardware behavior at that point.

## Checks on the next power cycle

| Observation | Next check |
|---|---|
| Only LED state, DONE or PCIe enumeration available | Record timestamped VCCINT and configuration status before loading the experimental design. Sample at startup and after the OS is ready. |
| Controller telemetry is zero, absent or disagrees with SysMon | Pause load tests. Verify the source, message integrity and timing. Keep invalid windows separate. |
| Both readings stay near 0.72 V | Preserve the setup. Record card revision, controller version, host or carrier, auxiliary power and adapter state. Use diagnostics validated for that operating point. |
| A restart brings back 0.85 V | Keep two spaced readings. Compare two independent cold starts with identical wiring, both early and after the system settles, before resuming load. |
| Controller target and measured voltage disagree | Check the effective supply, feedback, fault status and measurement point. Stop changing targets. |

For the next capture I want power, telemetry and configuration events on the same time axis. Keep the carrier, image and power configuration fixed and vary one condition at a time. Power down before changing debug cabling as described in [AMD UG1538](https://docs.amd.com/r/en-US/ug1538-alveo-debug/Connecting-the-Debug-Module). A passive capture of power-management traffic during startup could distinguish an explicit low target, skipped initialization and a mismatch between target and output. An empty capture could also mean recording began too late.

## Board controller versions and recovery options

**The board controller still runs its original firmware.** The 40 MiB backup I made before programming D8 covers only the FPGA configuration flash. It can’t restore the board controller or its settings.

I inspected two historical SN1022 1.1.1.1021 bundles offline, one for Gen3 x16 and one for single Gen4 x8. Their controller application regions matched byte for byte and carried version 3.0.10.1000. The initial board information reply showed 3.0.5. A later [D8S1 query](../../d8s1/README_EN.md) confirmed the full version as 3.0.5.1000. The archive checksums matched, but vendor authentication and compatibility with this revision remain unverified.

The historical code considers board identity and stored configuration. It has branches for 720 mV, 850 mV and skipping the target write. Some query paths can return a derived value. These are leads from a different release. The path taken by this card remains unknown, and an update has no demonstrated ability to keep it at 850 mV. The instantaneous VCCINT field in [AMD PG348](https://docs.amd.com/r/en-US/pg348-cms-subsystem/Register-Space) is read-only telemetry.

If the rail keeps coming up at 0.72 V, I’ll check the following before touching the controller.

1. **Match the board revision.** Match the actual part number, board revision, full controller version and permitted voltage settings to vendor maintenance documentation. Check stored configuration and skipped initialization first.
2. **Check that I can roll back.** Preserve controller firmware, settings and board-specific data separately. Confirm a usable recovery path and matching image. Continue with read-only diagnosis if recovery is uncertain.
3. **Check update scope.** The historical release notes describe Linux sfc with devlink or ethtool. The bundle also contains network management firmware, two FPGA stages and a UEFI driver. Establish whether controller-only maintenance is supported and which existing images a bundle could replace. The archived files are research material only.
4. **Repeat the power-up test.** After any future compatible, recoverable update, compare voltage traces across two independent cold starts under identical conditions. Check telemetry, module state, PCIe enumeration and short frames before endurance testing. One successful boot cannot establish a fix.

## Four other misleading readings

- **Perfect payloads can hide heavy correction.** In [OPT5](../development/README_EN.md) all 2,048 frames per direction passed while one channel accumulated nearly two million symbol errors in 30 seconds. I now compare per-lane deltas, corrected codewords, FCS and payloads.
- **A running clock can coexist with a dead link.** The [30-second Windows observation](../../d8/results/host-optics.txt) showed roughly 322 MHz on both MACs without PCS lock or FEC alignment. A [later controller read](../../d8s1/README_EN.md) showed both LPMode pins high. Log module presence, reset and LPMode alongside PCS and FEC status.
- **Check speed as well as endpoint count.** The [two x8 endpoints](../pcie/README_EN.md) negotiated Gen3 on this host. Enumeration verified bifurcation. Throughput still needs DMA measurements.
- **An hour can wrap a 32-bit frame count.** Reconcile the [725 samples](../../d8/results/counters.txt) by counter width, timestamp and direction after traffic drains. Sequential JTAG reads also introduce sampling skew.
