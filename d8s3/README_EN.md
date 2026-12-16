# D8S3 · One RX restart on QSFP2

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

## Source layout

The [top level](src/open_nic_shell.sv) connects [module readiness](src/d8_management.sv) to the [controller and AXI readout](src/n6_board.sv). Follow the restart request through the [CMAC subsystem](src/cmac_subsystem/cmac_subsystem.sv) to the [wrapper](src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv). The simulator extracts the controller and snapshot modules directly from the implementation sources.

The six files here, including the [image ID](script/n6_config.tcl), replace their counterparts in [D8](../d8/p9/). No intermediate overlays are needed. To assemble the full source tree, point `--upstream` at the [pinned OpenNIC Shell checkout](../NOTICE.md) or an existing p9 tree from the D8 prepare step.

```sh
python d8s3/prepare.py out/p12 --upstream out/p9
```

[prepare.py](prepare.py) verifies the [base hashes](../d8/p9/manifest.json) and [six replacements](overlay.json) before writing a new directory. It stops at source preparation. The D8 build flow still targets D8.
