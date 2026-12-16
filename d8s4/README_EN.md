# D8S4 · Draining two independent C2H queues

[中文](README.md) · [Development notes](../docs/development/README_EN.md) · [D8S3](../d8s3/README_EN.md)

A completion can still be stalled when the last payload beat reaches QDMA. D8S4 holds off the STOP acknowledgement until a marker has made the round trip through the local queue. Both endpoints use QID 0. Each has its own controller and waits for its own response.

* The [endpoint](src/utility/d8_endpoint.sv) requests a marker once outstanding traffic has drained.
* The [C2H datapath](src/utility/d8_c2h.sv) sends a 64-byte marker in one beat. An extra bit in the 44-bit completion FIFO distinguishes markers from ordinary packets.
* The [QDMA wrapper](src/utility/d8_qdma.sv) routes QSTS back to the controller. A matching response can arrive on the same cycle as the marker completion handshake. A timeout, bad token, wrong queue or port, or an error response latches a failure. A late reply cannot clear it.

The lab build passed synthesis and `link_design`. The pre-optimization netlist contains both PF0s and both marker controllers. Final routing, timing sign-off and host DMA tests are pending. Before testing a board, [check VCCINT](../docs/bring-up/README_EN.md) for a stable 0.85 V supply.

## Build

Run from the repository root with Python 3.10+ and Vivado on PATH. The reference setup uses Vivado 2026.2 with XCU26 support and licenses for bitstream generation with QDMA 5.1 and CMAC UltraScale+ 3.1. Use a short ASCII output path without spaces.

~~~sh
python -B d8s4/build.py out
~~~

The [build script](build.py) combines the D8 base, four D8S3 files (top level, management and CMAC integration) and the [five P13 replacements](overlay.json). It fetches [two pinned upstream inputs](../NOTICE.md) unless you supply an existing source tree with `--upstream out/p9`. Placement starts from scratch. The build writes `n6_44385334_lab.bit` and its matching `.ltx` to `out/p13/r4/` without connecting to a device.

To run the simulations before implementation, use this sequence instead, starting in a fresh output directory.

~~~sh
python -B d8s4/build.py out --until synth
python -B d8s4/sim/run.py all
python -B d8s4/build.py out --start route --until check
python -B d8s4/build.py out --start bit
~~~

[Implementation](flow/link.tcl) opens a fresh process for netlist linking, checks the two marker instances, then runs optimization, placement and routing. Compare the estimate in `placed.rpt` with `timing.rpt` after routing. Inspect `route_status.rpt`, `cdc_details.rpt` and `methodology_recheck.tsv` alongside it. The [export checks](validate.py) include a QDMA timing review on the reopened checkpoint. Existing CDC and TIMING-7 findings still need manual review.

## Simulation

These checks run with Python alone. They verify the local source hashes, exercise the frame checker with synthetic captures and test build sequencing and failure handling with mocked tool calls.

~~~sh
python -B d8s4/sim/run.py check
python -B d8s4/test_build.py
~~~

Pass an individual case to the [XSim runner](sim/run.py) in place of `all`. It looks for locally generated IP products under `out/p13`. Use `--build DIR` to change the parent of `p13` and `--work DIR` to select a fresh directory for repeat runs. Each case writes its own `result.log`.

| Case | Coverage |
|---|---|
| [fsm](sim/fsm.sv) | Extracts the controller from the production RTL. A four-bit watchdog shortens the four timeout tests. Also covers immediate, delayed and duplicate responses and packet ID wraparound. No prior synthesis required. |
| [ports](sim/tb.sv) | Loops each endpoint back to itself. Stalls ordinary completions, marker data and marker completions independently, checks STOP ordering and injects bad replies. |
| [wire](sim/wire.sv) | Cross-connects the two packet adapters at the CMAC interfaces with independent clocks. Each port sends 255 frames of 64 bytes followed by marker ID 256. The two replies arrive at different times. |

The public test uses Python to generate frames and check peer payloads and raw completions before QDMA inserts the color bit. It runs independently of the Windows C codec and driver used in the lab. QDMA, QSTS and the optical link are modeled. These tests do not measure PCIe DMA or optical throughput.
