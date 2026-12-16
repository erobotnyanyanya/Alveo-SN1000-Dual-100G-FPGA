# D8S4 · Draining two independent C2H queues

[中文](README.md) · [Development notes](../docs/development/README_EN.md) · [D8S3](../d8s3/README_EN.md)

On the last beat of a C2H packet, the data channel can have `TVALID`, `TREADY` and `TLAST` high while the completion channel still has `TREADY` low. The two streams have independent flow control. A driver that tears down the receive queue as soon as the data channel goes idle could leave the last completion stranded.

On `STOP`, the [endpoint](src/utility/d8_endpoint.sv) finishes packets already in flight and stops admitting new ones. It increments `outstanding` on the first beat of each accepted receive frame and decrements it when QDMA accepts the corresponding completion. Before requesting a marker, the endpoint waits for that counter to reach zero, the CMAC transmit path to drain and both C2H interfaces to go idle. A DMA fault blocks the request.

### Following a marker through the FIFO

The [C2H datapath](src/utility/d8_c2h.sv) sends one 64-byte marker to the local QDMA core per drain. It occupies one beat on the 512-bit interface and never reaches the optical port. The register slice carries `inject` alongside the payload as `c2h_ctrl_marker`. The control ECC calculation also includes `inject`.

When QDMA accepts the beat, the datapath queues the packet ID and marker flag in the completion FIFO. The flag occupies the extra bit that widened the FIFO from 43 to 44 bits. On readout it selects the marker controls and the packet-ID token for the completion. Accepting that completion leaves `outstanding` unchanged.

### Same queue number, independent replies

In the cross-connected simulation, each port receives 255 frames on QID 0 and sends marker ID 256. The testbench holds off the second reply for 3,000 local clock cycles and checks that the second STOP stays pending while the first endpoint can stop independently.

Each endpoint has its own PCIe hard block, QDMA instance, PF0 and 250 MHz stream clock. The [QDMA wrapper](src/utility/d8_qdma.sv) routes each core’s `QSTS` output directly to its local controller. A reply on one port cannot satisfy a request on the other, even when both IDs match.

For a valid `QSTS` beat with `opcode=0`, the controller checks the queue ID, port ID, token and three low status bits. Other opcodes are ignored. A reply can arrive as early as the marker completion handshake. Before software sees a successful `STOP`, the endpoint releases the datapath, waits for the quiet counter to expire and synchronizes the acknowledgement into the 125 MHz BAR2 clock domain.

Backpressure can delay a transfer. A single watchdog spans all four busy states, from marker injection through receipt of the reply. Changing states does not restart the timer. A timeout or an early, duplicate or mismatched reply latches a fault. A later match cannot clear it. A C2H drop or error reported by QDMA during drain also causes the endpoint to reject the pending `STOP`.

Host software still needs to check queue errors and writeback ownership before reclaiming the queue.

[Reopening the routed lab build](../docs/development/README_EN.md#d8s4-route) confirmed +0.019 ns setup slack and just +0.001 ns hold slack across the design. The 18 existing critical CDC destinations remain. The QDMA paths passed review and the offline D8S4 build is complete. The upgrade began after a [60-second idle check on D8S3](../docs/development/README_EN.md#d8s4-preflight).

D8S4 is in FPGA configuration flash. An [independent 40 MiB readback](../docs/development/README_EN.md#d8s4-flash) matched byte for byte. [After power-up](../docs/development/README_EN.md#d8s4-boot), D8S4 loaded automatically and both endpoints negotiated Gen3 x8. Neither port logged new errors during a 60-second idle check. The QSFP1 uncorrectable codeword count stayed at 3. Windows crashed once with stop code `0x50` before the driver change. The cause is unknown.

Both endpoints passed the [BAR0 and BAR2 checks](../docs/development/README_EN.md#d8s4-umdf) with the read-only UMDF 0.8.5.0 diagnostic driver. [KMDF 0.9.4](../docs/development/README_EN.md#d8s4-kmdf) subsequently loaded on both endpoints. The CPU copied one 64-byte frame each way between their buffers. Payload checks and cleanup passed. FPGA DMA remained disabled for that test.

With KMDF 0.9.5, [hardware DMA transferred one 64-byte frame each way](../docs/development/README_EN.md#d8s4-first-dma). Both frames matched. PORT0 failed the pre-ACK comparison of completion context word W4. The actual value was not logged. Testing stopped with both mappings retained and ACK, marker drain and cleanup incomplete. Host throughput remains untested.

[Two idle checks after restart](../docs/development/README_EN.md#d8s4-idle-recheck) showed no new errors. QSFP1 remains under review because the initial sample showed a prior loss of lock, 4,009 corrected codewords and 15 uncorrectable codewords. The host datapaths were disabled and DMA was not retried.

With [KMDF 0.9.6.0](../docs/development/README_EN.md#d8s4-cq-ack), both 64-byte frames matched and both endpoints passed CQ ACK and STOP marker checks. PORT0 C2H status remained at `0x300`. Queue drain is unconfirmed and both mappings remain in place. Sustained throughput has yet to be measured.

[KMDF 0.9.6.1](../docs/development/README_EN.md#d8s4-rx-w1) passed one 64-byte DMA frame each way, including both CQ ACK and STOP marker checks. TX status and credit counts cleared on both endpoints. PORT0 RX W1 still read `0x300`, and PORT1 did not reach the final check. Both mappings remain in place. Queue drain and sustained throughput are unverified.

The [KMDF 0.9.6.2 offline test](../docs/development/README_EN.md#d8s4-255-model) covers 255 frames per direction and adds an RX status sample before the first frame.

In the [KMDF 0.9.6.2 hardware test](../docs/development/README_EN.md#d8s4-255-hardware), both Gen3 x8 endpoints sent one batch of 255 frames each. All 510 frames (64 bytes each) and their completions matched. Both CQ ACK counts reached 255 and both STOP markers passed. RX W1 still read `0x300` on the first endpoint. Queue drain remains unconfirmed and sustained throughput is untested.

The [KMDF 0.9.6.3 offline regression](../docs/development/README_EN.md#d8s4-staged-go) passed. A single `GO` now has four checkpoints at 1, 32, 128 and 255 cumulative frames per endpoint.

[KMDF 0.9.6.3](../docs/development/README_EN.md#d8s4-staged-board) ran one staged transfer over two Gen3 x8 links, 255 frames per direction. All 510 payloads and completions matched. Both ACK and STOP marker checks passed. RX W1 changed from `0x200` to `0x300` on the first frame and stayed at `0x300` at the final check. Queue drain, ring wraparound and sustained throughput remain unverified.

The [KMDF 0.9.6.4 candidate](../docs/development/README_EN.md#d8s4-rx-writeback) passed offline tests with revised RX writeback and final-entry checks.

[KMDF 0.9.6.5](../docs/development/README_EN.md#d8s4-prefetch-board) verified 255 frames of 64 bytes in each direction over two Gen3 x8 links. Both endpoints passed CQ ACK and STOP. Disabling low-latency prefetch aligned the fetch counts, but RX W1 still read `0x300`. DMA buffers on both endpoints remain allocated pending drain verification. Sustained throughput is untested.

0.9.6.6 has passed offline model tests only.

Before testing a board, [check VCCINT](../docs/bring-up/README_EN.md) for a stable 0.85 V supply.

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
