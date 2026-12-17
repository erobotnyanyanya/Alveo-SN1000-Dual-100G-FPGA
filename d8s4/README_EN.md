# D8S4 / P13 · Draining Two Independent C2H Queues

**[中文说明 →](README.md)** · [Project home](../README_EN.md) · [D8 baseline](../d8/README_EN.md) · [D8S3](../d8s3/README_EN.md) · [Board bring-up](../docs/bring-up/README_EN.md) · [Development notes](../docs/development/README_EN.md)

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

Ordinary drain precedes the marker and has no dedicated RTL timeout. A stalled completion can keep `outstanding` nonzero indefinitely. Once the marker starts, `WATCH=23` gives about 33.55 ms at 250 MHz. The 3,000-cycle test delay is 12 µs. Experimental driver 0.9.6.9 budgets about 40 ms per endpoint for both phases together. A host timeout leaves DMA ownership uncertain. Keep the buffers mapped until drain is confirmed.

Host software still needs to check queue errors and writeback ownership before reclaiming the queue.

## Hardware Status and Experimental Driver Progression

> **Before testing on a card, [check `VCCINT`](../docs/bring-up/README_EN.md) for a stable `0.85 V` supply.** `D8S4` (source snapshot `P13`, `USERID` `0x44385334`) was timed and tested exclusively at the `0.85 V` operating point.

### 1. Timing Sign-Off, Flash Programming, and Idle Boot Checks

The offline `D8S4` lab build is complete: [reopening the routed checkpoint](../docs/development/README_EN.md#d8s4-route) confirmed design-wide setup slack (`WNS`) of **`+0.019 ns`** and hold slack (`WHS`) of **`+0.001 ns`**, all `371` QDMA paths passed pin-to-pin review, and the `18` pre-existing Critical CDC destinations remain open for manual review.

Following a [60-second pre-upgrade idle check on `D8S3`](../docs/development/README_EN.md#d8s4-preflight), `D8S4` was programmed into FPGA configuration flash and verified byte for byte through an [independent `40 MiB` flash readback](../docs/development/README_EN.md#d8s4-flash). [On power-up after a host shutdown](../docs/development/README_EN.md#d8s4-boot), `D8S4` booted automatically from flash and both endpoints negotiated **Gen3 x8** (against a Gen4 x8 design target). Neither optical port logged new errors during a 60-second post-boot idle window, while `QSFP1`'s cumulative uncorrectable codeword counter read `3` at both ends of the window; prior to swapping drivers, Windows hit one unexplained stop `0x50` bugcheck. Across [two subsequent 60-second idle checks after a restart](../docs/development/README_EN.md#d8s4-idle-recheck), no new errors accumulated, though `QSFP1` remains flagged for review because its initial sample showed an earlier loss of lock, `4,009` corrected codewords, and `15` uncorrectable codewords with host datapaths disabled.

### 2. Staged Host Register and Experimental KMDF Bring-Up

Both endpoints first passed read-only [`BAR0` and `BAR2` verification](../docs/development/README_EN.md#d8s4-umdf) under diagnostic driver `UMDF 0.8.5.0`, followed by step-by-step bring-up with experimental Windows KMDF builds (the drivers are unpublished work-in-progress and do not yet operate as a general-purpose NIC):

| Driver milestone | Test scope | Observed hardware / model boundary |
|---|---|---|
| [`KMDF 0.9.4`](../docs/development/README_EN.md#d8s4-kmdf) | Dual-endpoint load & WDF buffers | Allocated common buffers on both endpoints, copied one 64 B frame each way **on the CPU**, verified payloads, and released resources in reverse order; **FPGA DMA stayed disabled**. |
| [`KMDF 0.9.5`](../docs/development/README_EN.md#d8s4-first-dma) | First live hardware DMA frame pair | Hardware DMA transferred one 64 B frame in each direction with byte-exact payloads, but `PORT0` failed a **pre-ACK** check on completion context word `W4` (actual value unlogged); halted with mappings retained and ACK, marker drain, and cleanup incomplete. |
| [`KMDF 0.9.6.0`](../docs/development/README_EN.md#d8s4-cq-ack) / [`0.9.6.1`](../docs/development/README_EN.md#d8s4-rx-w1) | Single-frame CQ ACK & `STOP` markers | Verified one 64 B DMA frame each way, and **both endpoints passed CQ ACK and `STOP` marker checks**. Under `0.9.6.1`, TX status and credit counters cleared to zero on both endpoints, but invalidating hardware/credit contexts on `PORT0` still left `RX W1` (C2H status) at `0x300`, stopping ahead of `PORT1`'s final check with mappings held. |
| [`KMDF 0.9.6.2` offline](../docs/development/README_EN.md#d8s4-255-model) | 255-frame behavioral model | Fixed batches at `255` × 64 B frames per direction and added a pre-traffic RX status baseline sample before frame 1. |
| [`KMDF 0.9.6.2` hardware](../docs/development/README_EN.md#d8s4-255-hardware) | Single 255-frame batch per direction | Across both Gen3 x8 endpoints, hardware DMA transferred one batch of **`255 × 64 B` frames each way (`510` frames total)**; all `510` payloads and `510` completions matched with zero new FEC errors, **both CQ ACK counts reached `255`, and both `STOP` markers passed**. Hardware RX descriptor fetch index reached `255` and credits dropped to `0`, yet **`RX W1` on the first endpoint still read `0x300`** after `STOP`, halting before the second endpoint's final check with mappings retained and auto-retry disabled. |

### RX status after STOP

The [KMDF 0.9.6.3 offline regression](../docs/development/README_EN.md#d8s4-staged-go) passed. A single `GO` now has four checkpoints at 1, 32, 128 and 255 cumulative frames per endpoint.

[KMDF 0.9.6.3](../docs/development/README_EN.md#d8s4-staged-board) ran one staged transfer over two Gen3 x8 links, 255 frames per direction. All 510 payloads and completions matched. Both ACK and STOP marker checks passed. RX W1 changed from `0x200` to `0x300` on the first frame and stayed at `0x300` at the final check. Queue drain, ring wraparound and sustained throughput remain unverified.

[0.9.6.4](../docs/development/README_EN.md#d8s4-writeback-board) revised RX writeback and last-entry checks. All 510 frames matched. Both endpoints passed CQ ACK and STOP with no new FEC errors. Both still reported RX W1 `0x300`.

[KMDF 0.9.6.5](../docs/development/README_EN.md#d8s4-prefetch-board) verified 255 frames of 64 bytes in each direction over two Gen3 x8 links. Both endpoints passed CQ ACK and STOP. Disabling low-latency prefetch aligned the fetch counts, but RX W1 still read `0x300`. DMA buffers on both endpoints remain allocated pending drain verification. Sustained throughput is untested.

In 0.9.6.5, credits, fetched and fetch CIDX went from `303 / 279 / 255` to `255 / 255 / 255`. The 0.9.6.6 model tracks RX state through the PG302 invalidation sequence, with an optional extra second of read-only observation. [0.9.6.7](../docs/development/README_EN.md#d8s4-recovery-model) adds same-boot recovery checks and simulated queue recreation for up to 16 batches.

[KMDF 0.9.6.7](../docs/development/README_EN.md#d8s4-recovery-board) on hardware passed all 510 frame checks and both CQ ACK and STOP marker checks. All 110 initial RX W1 reads on each endpoint returned `0x300`. Three delayed checks still left both mappings on hold. The driver never reached queue recreation or unload.

[0.9.6.8](../docs/development/README_EN.md#d8s4-wrap-model) added a 256th frame to exercise descriptor wrap. On the [two Gen3 x8 endpoints](../docs/development/README_EN.md#d8s4-wrap-board), all 512 frames matched. CQ ACK reached 256 on each side and both STOP checks passed. After the index wrapped to zero and credits cleared, RX W1 still read `0x300` in all 110 samples per endpoint and on three delayed recovery attempts. Both buffers remain allocated. QSFP1 retained `S4_REVIEW_REQUIRED` due to an earlier loss of lock.

[KMDF 0.9.6.9](../docs/development/README_EN.md#d8s4-clear-board) switched the RX software context command from `INV` to `CLEAR`. RX W1 returned to zero on both endpoints. The driver released the buffers and rebuilt both queues without a reboot. All 1,024 frames across two rounds matched.

NDIS networking, dual Gen4 x8 negotiation and sustained throughput remain untested.

## Build

Run all commands from the **repository root** with Python 3.10+ and Vivado on `PATH` (or pass `--vivado`). The reference setup uses Vivado 2026.2 with `xcu26-vsva1365-2L-e` device support and bitstream generation licenses for `QDMA 5.1` and `CMAC UltraScale+ 3.1`. Supply a short, space-free ASCII output directory:

~~~sh
python -B d8s4/build.py out
~~~

The [build script](build.py) assembles the [`D8` (`P9`)](../d8/p9/) base, inherits four [`D8S3`](../d8s3/README_EN.md) files (top-level `open_nic_shell.sv`, `d8_management.sv`, and the two CMAC files), and applies the [five `P13` replacements](overlay.json). On first run it downloads [two pinned upstream files](../NOTICE.md) unless you point `--upstream out/p9` at an existing `D8` tree or pinned OpenNIC Shell checkout. Placement and routing run from scratch without any reference DCP, writing `n6_44385334_lab.bit` and `n6_44385334_lab.ltx` under `out/p13/r4/` without connecting to hardware.

To run the XSim testbenches right after synthesis before continuing to place-and-route, start in a fresh output directory and use this four-step sequence:

~~~sh
python -B d8s4/build.py out --until synth
python -B d8s4/sim/run.py all
python -B d8s4/build.py out --start route --until check
python -B d8s4/build.py out --start bit
~~~

[build.py](build.py) starts a fresh Vivado process for [link_design](flow/link.tcl) and checks for two independent `d8_marker` instances before optimization. Use `placed.rpt` for estimates and `timing.rpt` for post-route slack. Review `route_status.rpt`, `cdc_details.rpt` and `methodology_recheck.tsv` alongside them. After [report validation](validate.py), the build reopens `routed.dcp` in Vivado to check the QDMA `TIMING-16` paths. Review the 18 existing Critical CDC destinations and three `TIMING-7` clock pairs on each build.

## Simulation

Run source-hash verification, synthetic Python frame/completion vector checks, and mocked build-driver unit tests with Python alone (no Vivado required):

~~~sh
python -B d8s4/sim/run.py check
python -B d8s4/test_build.py
~~~

Run `python -B d8s4/sim/run.py fsm` with XSim to exercise the controller without building the IP. Only `ports` and `wire` need the IP products from `synth`. [sim/run.py](sim/run.py) looks under `out/p13` by default. Pass `--build DIR` to select another parent of `p13`. Each suite writes `result.log` under `out/s4_sim/<suite>/`. For repeat runs, choose a fresh directory with `--work DIR`.

| Case | Testbench & coverage |
|---|---|
| [`fsm`](sim/fsm.sv) | Extracts `d8_marker` directly from [`d8_c2h.sv`](src/utility/d8_c2h.sv) with a shortened 4-bit (16-cycle) watchdog, covering same-cycle and delayed `QSTS` replies, unrelated opcodes, premature/duplicate replies, 16-bit packet-ID wraparound, and timeouts across all four busy phases. **Requires no prior synthesis.** |
| [`ports`](sim/tb.sv) | Loops each endpoint back to itself at the CMAC interface. Independently stalls ordinary completions, marker payload beats, and marker completions, verifies `STOP` ordering, and injects mismatched `qid`, `port_id`, `token`, status bits, and late valid replies after a fault. |
| [`wire`](sim/wire.sv) | Cross-connects both packet-adapter and endpoint RTL instances across an asynchronous single-beat link model at the CMAC boundary. Each port sends `255` × 64-byte frames followed by marker `ID 256` while the two `QSTS` replies return at deliberately staggered times. |

Keep the public Python flow distinct from the lab co-simulation: the public [`sim/run.py`](sim/run.py) harness uses Python to generate test frames and verify peer 512-bit payloads and raw completions (prior to QDMA color-bit insertion), whereas the Windows C codec and experimental drivers used during lab co-simulation are not packaged here. Because QDMA hard IP, `QSTS`, and the optical link are modeled in XSim, these simulations verify flow-control and drain handshakes rather than physical PCIe host-memory DMA or optical throughput. Files in `d8s4/` retain their upstream and project [`Apache-2.0`](../LICENSES/Apache-2.0.txt) / [`CERN-OHL-S-2.0`](../LICENSES/CERN-OHL-S-2.0.txt) licenses; see [`../NOTICE.md`](../NOTICE.md) for attribution.
