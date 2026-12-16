# D8S3 / P12 · Paired Idle Measurements Across a QSFP2 RX Restart

**[中文说明 →](README.md)** · [Project home](../README_EN.md) · [D8 baseline](../d8/README_EN.md) · [D8S2 startup experiment](../d8s2/README_EN.md) · [Board bring-up](../docs/bring-up/README_EN.md) · [Development log](../docs/development/README_EN.md#d8s3) · [Next: D8S4](../d8s4/README_EN.md)

On [D8S2](../d8s2/README_EN.md), the fraction of corrected codewords at QSFP2 fell from 48.84% to 22.06% over roughly half an hour without a reset or a cable change. Symbol errors were concentrated on RX CH1. A lower reading after a restart could just reflect the time spent waiting.

`D8S3` (source snapshot `P12`, JTAG `USERCODE` `0x44385333`) brackets a single GTM receiver restart with two back-to-back 60-second idle captures **on the same FPGA boot**, latching four 256-bit counter snapshots on chip:

1. **Pre-restart baseline (`60 s`)**: Once both cages finish `D8S2` board-controller initialization (`s3_ready = 1`) and both optical ports hold continuous lock for `2 seconds`, hardware records start and end snapshots across a 60-second idle window (`S3_PRE`).
2. **One-shot `QSFP2` GTM RX reset pulse**: Provided host DMA leases and the onboard optical self-test are idle, the controller asserts `gtwiz_reset_rx_datapath` on logical port `0` (`QSFP2`, all four GTM RX lanes together) for `16` clock cycles at `125 MHz`. Neither the TX datapaths nor PCIe receive this pulse, though the link partner on `QSFP1` may briefly observe a remote fault during relock.
3. **Post-restart window (`60 s`)**: After seeing the RX reset acknowledgement, reacquiring lock, and holding clean lock for another `2 seconds`, hardware captures start and end snapshots across a second 60-second idle window (`S3_POST`).

Software computes `mod 2³²` counter deltas strictly inside each window (`PRE` end minus start; `POST` end minus start) and **avoids subtracting across the reset pulse**, since an RX datapath reset can zero live MAC counters and make a cleared register look like vanished errors. Keep one hard-IP detail in mind as well: although `s3_ctrl` issues only one reset pulse per boot, the CMAC core contains an internal `750 ms` alignment watchdog that can trigger additional RX retries on its own; whenever `relock_ms` reaches or exceeds `750 ms`, the controller's single-request flag cannot tell how many internal receiver resets actually took place.

**The [first hardware run](../docs/development/README_EN.md#d8s3-restart) returned `BOTH_CLEAN`.** D8S3 loaded from flash on restart. AC removal was not confirmed. Both host links trained at Gen3 x8. QSFP2 took about 2 ms to relock. Each 60-second window counted 1,171,875,000 codewords with no corrections, uncorrectable codewords or symbol errors. A separate 300-second idle capture showed no new errors on either port.

CH1 was already clean before the pulse, so this run could not establish whether restarting RX helps. The `CH1_TO_ZERO` result in the readback testbench comes from synthetic counter inputs. No traffic was sent during the hardware trial.

## Build a bitstream

Run all commands from the **repository root** using Python 3.10+ and Vivado 2026.2 with `xcu26-vsva1365-2L-e` device support and bitstream licenses for `QDMA 5.1` and `CMAC UltraScale+ 3.1`. Put Vivado on `PATH` (or pass `--vivado` with the executable path) and choose a short, space-free ASCII output directory:

```sh
python -B d8s3/build.py out
```

On first run, [`build.py`](build.py) downloads [two pinned upstream files](../NOTICE.md) and verifies SHA-256 digests against both the [`D8` base manifest](../d8/p9/manifest.json) and [`overlay.json`](overlay.json). Air-gapped builds can pass `--upstream out/p9` to reuse a staged `D8` tree or point `--upstream` at a matching OpenNIC Shell checkout.

Note the difference between the lab build and this public flow: on the development machine, `D8S3` reused cell placements incrementally from a routed `D8S2` checkpoint (closing at `WNS +0.019 ns` and `WHS +0.001 ns`), whereas [`build.py`](build.py) **places and routes from scratch without any `D8S2` DCP**. Because Vivado hit an access violation when `open_run` reloaded IP constraints inside the synthesis process, the public flow also launches a fresh Vivado process for `link_design`.

Finished artifacts land in `out/p12/r4/n6_44385333_lab.bit` and `out/p12/r4/n6_44385333_lab.ltx`. The build script stops at local file export without touching hardware or flash. **Verify `VCCINT` is holding at `0.85 V` before board testing**—see the [bring-up notes](../docs/bring-up/README_EN.md).

### Stop and resume

To inspect synthesis outputs or run XSim before place-and-route, replace the single command above with this three-step sequence against the same output directory:

```sh
python -B d8s3/build.py out --until synth
python -B d8s3/build.py out --start route --until check
python -B d8s3/build.py out --start bit
```

| Stage | Script & actions |
| --- | --- |
| `prepare` | [`prepare.py`](prepare.py) stages and hashes the `out/p12` source tree using Python alone |
| `project` | Creates the Vivado project and verifies pinout, both host QDMA endpoints, and debug IP |
| `synth` | [`flow/synth.tcl`](flow/synth.tcl) synthesizes IPs and the top-level shell checkpoint, then exits |
| `route` | [`flow/link.tcl`](flow/link.tcl) links the netlist in a fresh process, runs `opt_design`, placement, and routing, and writes timing reports plus an [RX reset fanout audit](flow/audit_rx.tcl) (`s3_rx_paths.txt`) |
| `check` | [validate.py](validate.py) checks the reports. The build then reopens `routed.dcp` in Vivado for a path-by-path `TIMING-16` review. The lab build had 371 QDMA paths to check. |
| `bit` | Re-verifies reports and checkpoint SHA-256 on resume, runs [`flow/bit.tcl`](flow/bit.tcl) to write `.bit` and `.ltx`, and checks part identity, `USERID` (`0x44385333`), and the 8-core debug probe map |

Under `out/p12/r4/`, compare the post-placement estimate in `placed.rpt` against sign-off timing in `timing.rpt`, alongside `route_status.rpt`, `bus_skew.rpt`, `pulse_width.rpt`, `drc.rpt`, `cdc_details.rpt`, and `methodology_recheck.tsv`. Validation diffs critical CDC destinations and `TIMING-7` clock pairs against `D8S2`'s known baseline (18 CDC endpoints and 3 clock pairs), though those existing crossings still require manual review on every build. Start in a fresh output directory whenever RTL or XDC files change.

<a id="readback"></a>

## Read the RX counters on your card

Hardware executes the `D8S3` sequence autonomously once per FPGA boot and holds all four snapshots in registers, so connecting JTAG after startup is fine—re-running the readback command neither re-triggers the RX reset nor clears counters.

Use the matching `.bit` and `.ltx` from the same build. The reader expects `D8S3` booted from flash with `VCCINT` near `0.85 V`, both QSFP28 ports cabled in [same-card OM4 loopback](../README_EN.md#line-rate-test), both host PCIe links up with DMA queues disabled, and the onboard packet generator off (no DMA throughput is exercised here). In Vivado Hardware Manager, open the target, select the `XCU26` device, `cd` to the **repository root** in the Tcl console, and run:

```tcl
source d8s3/readback/observe.tcl
::d8s3::readback out/p12/r4/n6_44385333_lab.ltx out/run01
```

Pass a fresh output folder on every capture. [`observe.tcl`](readback/observe.tcl) attaches probe metadata locally without writing or resetting the card, polls up to `280 seconds` for a terminal controller phase, and reads the 48-word AXI readout window **twice**—writing `trial.hex`, `trial_confirm.hex`, and `observe.log` (only the 14-word `GPR2` status header is read; UART trace RAM is untouched).

To append `60` or `300` seconds of live dual-port monitoring right after reading the stored trial, pass the duration as a third argument, e.g. `::d8s3::readback out/p12/r4/n6_44385333_lab.ltx out/run02 300`. **That five-minute follow-up is a separate host-polled VIO stream, not a third hardware snapshot stored on chip**; the two autonomous hardware windows remain fixed at 60 seconds each.

From a system shell at the **repository root**, decode the capture with [`report.py`](readback/report.py) (substitute `out/run02` for an extended VIO capture):

```sh
python -B d8s3/readback/report.py out/run01
```

`S3_PRE` and `S3_POST` print `QSFP2` corrected/total codewords, uncorrectable codewords, and `CH1..CH4` symbol error deltas before and after the RX restart. The printed percentage is the **fraction of codewords corrected by RS-FEC, not a bit error rate (BER)**. Within each stored 60-second window, the decoder takes a single `mod 2³²` difference; across an optional 60 s or 300 s live VIO run, it sums consecutive one-second `mod 2³²` deltas so five-minute totals remain exact across multiple 32-bit rollovers. The stored symbol deltas are residues modulo 2³². Two snapshots alone cannot tell how many full wraps occurred.

| Outcome | Interpretation |
| --- | --- |
| `BOTH_CLEAN` | Zero errors in both windows; the fault never appeared on this boot, so retrain efficacy is untested |
| `CH1_TO_ZERO` | PRE has corrected codewords, no uncorrectable codewords and symbol errors on CH1 alone. POST is clean. One run cannot establish causality. |
| `POST_ERRORS` | Corrections, uncorrectable codewords, or symbol errors persisted or appeared after retraining |
| `PRE_OTHER_ERRORS` | Errors outside the isolated `CH1` pattern appeared before the reset, followed by a clean post-reset window |

Any nonzero exit (`S3_REVIEW_REQUIRED`) means a check tripped: inspect `phase`, `error`, `issued`, `rx_seen`, `tx_seen`, and `relock_ms` first. Timeouts, rail/temperature out-of-bounds readings, or any discrepancy between `trial.hex` and `trial_confirm.hex` (outside the two live frequency-meter words) fail the run. A window classification can print before the remaining checks finish. Check the exit status even if the windows are clean.

You can exercise the entire Tcl reader and Python decoder offline without a board or Vivado installation using Python 3.10+ with `tkinter`/Tcl:

```sh
python -B d8s3/readback/test_observe.py
```

[`test_observe.py`](readback/test_observe.py) drives `observe.tcl` against mocked AXI, SysMon, and VIO targets across slow module init, `2³²` counter wraps, sticky flags, `750 ms` watchdog warnings, and timeout faults. Note that the lab hardware capture used an internal JTAG connection wrapper; the public `observe.tcl` entry point has only been verified offline through this test suite.

## Run the testbenches

From the **repository root**, run the offline hash check with Python alone (you can also run `python -B d8s3/test_build.py` to unit-test build staging and checkpoint guards), then launch all three XSim testbenches (tested on Vivado 2026.2; source Vivado first or pass `--vivado` pointing to the installation root containing `bin` and `data`):

```sh
python -B d8s3/sim/run.py check
python -B d8s3/sim/run.py
```

Replace `check` with an individual suite name (`rx`, `readback`, or `uart`) to run one testbench at a time:

- [`rx`](sim/s3_tb.sv): Runs 13 parallel controller scenarios covering the 16-cycle pulse width, host/self-test interlocks, loss of lock during measurement, sticky abort states, and timeouts.
- [`readback`](sim/readback_tb.sv): Drives synthetic counters across a `2³²` rollover, transfers four snapshots across the clock-domain handshake, reads the 48-word AXI window twice under read backpressure, and validates decoding via [`sim/check.py`](sim/check.py) (the `CH1`-errors-to-zero transition in this bench is an injected synthetic vector, not a hardware capture).
- [`uart`](sim/uart_tb.sv): Clocks the 50 MHz startup sequencer at 434 cycles/bit with shortened inter-command waits, synthesizing replies directly from the public RTL predicates to test an initial module-ID read failure, automatic retry, `s3_ready` assertion after both cages pass, and reset clear (because replies derive from the RTL match predicates, this test exercises FSM control flow without independently validating the command ROM bytes).

## Source layout and licensing

The six files under `d8s3/`—including `0x44385333` in [`script/n6_config.tcl`](script/n6_config.tcl)—directly overlay [`D8` (`P9`)](../d8/p9/) without needing `D8S1` or `D8S2` in between:

- [`src/open_nic_shell.sv`](src/open_nic_shell.sv) routes dual-cage module readiness (`s3_ready`) from [`src/d8_management.sv`](src/d8_management.sv) into [`src/n6_board.sv`](src/n6_board.sv), which houses the `s3_ctrl` experiment FSM and the 48-word `board_readout` AXI slave.
- `s3_pulse` feeds logical port `0` (`QSFP2`) only, passing through [`src/cmac_subsystem/cmac_subsystem.sv`](src/cmac_subsystem/cmac_subsystem.sv) into `gtwiz_reset_rx_datapath` inside [`src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv`](src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv), where the `s3_capture` snapshot block is appended. The RX test in [sim/run.py](sim/run.py) extracts `s3_ctrl` from `n6_board.sv` and `s3_capture` from the CMAC wrapper.

To stage a verified `out/p12` source tree without launching Vivado, run `python d8s3/prepare.py out/p12 --upstream out/p9` from the repository root. Files in this overlay retain their upstream and project [`Apache-2.0`](../LICENSES/Apache-2.0.txt) / [`CERN-OHL-S-2.0`](../LICENSES/CERN-OHL-S-2.0.txt) licenses; see [`../NOTICE.md`](../NOTICE.md) for per-file attribution.
