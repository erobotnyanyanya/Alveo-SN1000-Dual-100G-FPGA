# D8S3 · QSFP2 RX restart experiment

[中文](README.md) · [Development notes](../docs/development/README_EN.md#d8s3)

After a cold boot with D8S2, both ports stayed in lock while the FEC counters kept climbing on QSFP2 CH1. Over four idle captures the fraction of corrected codewords fell from 48.84% to 22.06% without intervention. That drift makes a single reading after a reset hard to interpret.

D8S3 takes two 60-second idle measurements on the same boot. The first starts once both modules are ready and both ports have held lock for two seconds. With DMA and the packet test idle, the controller pulses the GTM RX datapath reset for 16 cycles at 125 MHz. All four QSFP2 lanes restart together. The second window requires a reset acknowledgement, reacquisition of lock and another two seconds of stable lock. Neither TX nor PCIe gets a reset pulse, though the peer may briefly report a fault.

Each window has its own start and end snapshots. Subtracting across the restart would mix two counter epochs.

## Run the testbenches

Use Python 3 from the repository root. The first command checks source hashes without Vivado. The second runs all three tests with XSim (tested with Vivado 2026.2). Source the Vivado environment first or pass `--vivado` followed by the installation directory containing `bin` and `data`.

```sh
python -B d8s3/sim/run.py check
python -B d8s3/sim/run.py
```

To run one test, replace `check` with its name.

* [rx](sim/s3_tb.sv) exercises the one-shot controller in 13 scenarios including interlocks, pulse width, loss of lock and timeouts.
* [readback](sim/readback_tb.sv) drives synthetic counters across a 32-bit wrap, transfers four snapshots across the clock boundary and reads the 48-word AXI window twice under backpressure. The [decoder](sim/check.py) expects injected CH1 errors before the restart and none afterwards. That transition is a test vector.
* [uart](sim/uart_tb.sv) runs at 50 MHz with 434 clocks per bit and shorter inter-command delays. The first module ID read fails once. The bench checks retry behavior, readiness after both cages pass and deassertion on reset. It constructs replies from the RTL predicates, so it exercises the state machine without a private capture but cannot independently validate the command table.

The controller issues one request per trial. The CMAC watchdog can retry after 750 ms, so the request count alone cannot tell us how many times the receiver restarted.

[First board run](../docs/development/README_EN.md#d8s3-restart) · `BOTH_CLEAN`. QSFP2 recorded no corrections in either idle window. The CH1 fault was absent before the reset request, so this run cannot establish whether the reset helps.

## Build a bitstream

Run from the repository root with Python 3.10+ and Vivado on PATH, or pass `--vivado` with the executable path. The reference toolchain is Vivado 2026.2 with device support for `xcu26-vsva1365-2L-e` and licenses for bitstream generation with QDMA 5.1 and CMAC UltraScale+ 3.1. Keep the output path short, ASCII only and free of spaces.

```sh
python -B d8s3/build.py out
```

The [driver](build.py) fetches [two pinned upstream files](../NOTICE.md) and verifies the [base](../d8/p9/manifest.json) and [overlay](overlay.json) hashes. For an offline build, add `--upstream out/p9` or point that option at the matching OpenNIC Shell checkout. Placement and routing start from scratch without a D8S2 checkpoint.

Look for `n6_44385333_lab.bit` and `n6_44385333_lab.ltx` under `out/p12/r4/`. The build never connects to a board. **Verify that VCCINT holds at 0.85 V before board tests.** See the [bring-up notes](../docs/bring-up/README_EN.md).

### Stop and resume

Use these commands in place of the one above to inspect intermediate results. Start with a fresh output directory and keep it for all three invocations.

```sh
python -B d8s3/build.py out --until synth
python -B d8s3/build.py out --start route --until check
python -B d8s3/build.py out --start bit
```

* `prepare` [assembles the sources](prepare.py) with Python alone. `project` creates the Vivado project and checks pin assignments, both host endpoints and debug IP.
* [synth](flow/synth.tcl) stops once the IP and top-level checkpoint are ready. [route](flow/link.tcl) links that netlist in a fresh process, runs optimization, placement and routing, then writes timing reports and an [RX path audit](flow/audit_rx.tcl).
* [check](validate.py) validates the reports and reopens the routed design to check the individual QDMA paths flagged by TIMING-16. Resuming at [bit](flow/bit.tcl) repeats those checks before export. The driver verifies the device, image ID and debug probe layout.

Compare the placement estimate in `placed.rpt` with final slack in `timing.rpt`. The same directory contains `route_status.rpt`, `bus_skew.rpt`, `pulse_width.rpt`, `drc.rpt`, `cdc_details.rpt` and `methodology_recheck.tsv`. The checks flag changes against D8S2's known CDC destinations and TIMING-7 clock pairs. Review the existing crossings even on a successful build. Use a new output directory after changing sources or constraints.

## Source layout

The [top level](src/open_nic_shell.sv) connects [module readiness](src/d8_management.sv) to the [controller and AXI readout](src/n6_board.sv). Follow the restart request through the [CMAC subsystem](src/cmac_subsystem/cmac_subsystem.sv) to the [wrapper](src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv). The simulator extracts the controller and snapshot modules directly from the implementation sources.

The six files here, including the [image ID](script/n6_config.tcl), replace their counterparts in [D8](../d8/p9/). No intermediate overlays are needed. To assemble the full source tree, point `--upstream` at the [pinned OpenNIC Shell checkout](../NOTICE.md) or an existing p9 tree from the D8 prepare step.
