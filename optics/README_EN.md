# Early Dual-100GbE Store-and-Forward & Optical Testbenches

**[中文说明 →](README.md)** · [Project home](../README_EN.md) · [Development log](../docs/development/README_EN.md) · [Board bring-up](../docs/bring-up/README_EN.md) · [D8 baseline](../d8/README_EN.md)

These tests exercise the SN1000 datapath at the MAC AXI-Stream boundary, independently of PCIe, QDMA and the Windows driver. Both run offline in Vivado XSim without a board or generated vendor IP:

- [`rtl/sn1000_forward_path.sv`](rtl/sn1000_forward_path.sv): a dual-port **store-and-forward** bridge that moves complete Ethernet frames across independent per-port RX and TX clock domains and pads short frames to 60 bytes ahead of CMAC FCS insertion.
- [`rtl/sn1000_optical_test.sv`](rtl/sn1000_optical_test.sv): the early standalone **optical packet generator and checker** (256 single-beat 64-byte frames per burst, independent of PCIe; later widened to 8,192-byte payloads and 33-bit counters in [D8](../d8/README_EN.md) for the one-hour endurance run).

## Running the Offline Simulations

From the **repository root** in a shell with Vivado tools (`xvlog`, `xelab`, `xsim`), Python 3, and Git on `PATH` (retested locally with Vivado 2026.2), check out the pinned revision of [Taxi](https://github.com/fpganinja/taxi) alongside the repository and run [`test.py`](test.py):

~~~sh
git clone https://github.com/fpganinja/taxi.git ../taxi
git -C ../taxi checkout --detach cc70b270b910d369ab1ad7b3855e76399fd461f1
python optics/test.py ../taxi
~~~

[`test.py`](test.py) reads five RTL dependencies from the local Taxi checkout at commit `cc70b270b910d369ab1ad7b3855e76399fd461f1` (`taxi_axis_if.sv`, `taxi_sync_reset.sv`, `taxi_sync_signal.sv`, `taxi_axis_async_fifo.sv`, and `taxi_axis_pad.sv`) and executes everything inside an isolated temporary directory:

| Top module | Testbench | Coverage | Pass marker |
|---|---|---|---|
| `tb_forward` | [`tb/tb_forward.sv`](tb/tb_forward.sv) | Bidirectional 60–9214 B frames across four asynchronous clocks, periodic TX backpressure, bad-frame drop, mid-frame reset, FIFO saturation and recovery | `ALL_TESTS_PASSED` |
| `tb_optical_test` | [`tb/tb_optical_test.sv`](tb/tb_optical_test.sv) | Cross-connected 256-frame bursts, single-bit payload corruption at sequence number 17, and mid-burst `link_ready` loss latching | `OPTICAL_TEST_SIM_PASSED` |

The checkout command pins the Taxi revision. The script uses the source tree it is given without checking its commit. It also passes any [C3](../c3/README_EN.md) `*.sv` files and [D8 utility](../d8/p9/src/utility/) `d8_*.sv` files to `xvlog -sv`. Only the two tops above go through `xelab` and `xsim`. The PCIe and QDMA designs are outside these simulations.

## A bad frame can look fine until the last beat

A 100-byte frame takes two beats on a 512-bit stream. If the MAC flags an error on `tuser` with `TLAST`, a cut-through transmitter may already have sent the first 64 bytes.

The [forwarding path](rtl/sn1000_forward_path.sv) spends 32 KiB per RX port on a `taxi_axis_async_fifo` with `FRAME_FIFO=1`. The first beat waits for the entire frame. The FIFO is configured to drop bad frames, frames too large for the FIFO and frames that overflow it. With the default `LOCAL_LOOPBACK=0`, RX 0 feeds TX 1 and RX 1 feeds TX 0.

The design assumes the CMAC strips the FCS on receive and adds it on transmit. A `taxi_axis_pad` stage pads short frames to 60 bytes before the four-byte FCS. The shortest test frame is exactly 60 bytes, so this suite does not exercise padding a shorter input.

### Crossing the 64-byte boundary

The [forwarding testbench](tb/tb_forward.sv) runs RX 0, RX 1, TX 0 and TX 1 with half-periods of 1.55, 1.57, 1.56 and 1.54 ns respectively. With periodic backpressure enabled, TX asserts `TREADY` for four cycles out of seven.

For a 64-byte frame, the first beat carries `TLAST` and all 64 bits of `TKEEP` are set. One more byte moves `TLAST` to the second beat, where only `TKEEP[0]` is set. Across both directions the suite covers 60, 64, 65, 100, 1514 and 9214 bytes. The 9214-byte case exercises multi-beat buffering here. The [D8 host path](../d8/README_EN.md) accepts 64–1518 bytes.

| Stimulus | Expected result |
|---|---|
| Assert `tuser` only on the last beat of a 100-byte frame | `bad_frames[0]` increments once. The peer sees no part of that frame. |
| Reset after four beats without `TLAST` | No fragments emerge after reset. A fresh 100-byte frame gets through in each direction. |
| Hold TX `TREADY` low and send 80 frames of 1500 bytes from port 0 | `overflow > 0` and `accepted + overflow == 80`. The accepted prefix drains intact and in order. A subsequent 1514-byte frame gets through. |

## Corruption and loss of link

The [generator testbench](tb/tb_optical_test.sv) cross-connects two [generator/checker instances](rtl/sn1000_optical_test.sv) on a shared 250 MHz simulation clock. It runs 0 → 1 and then 1 → 0, expecting 256 good frames on each run.

The third run goes from 0 to 1 with `TDATA[0]` inverted when `sent == 17`. Sequence numbers start at zero, so this corrupts **frame 18**. The checker expects 255 good frames and one bad frame.

On the last run, the bench drops `link_ready` for two cycles after 100 clocks. With 31 idle cycles between accepted beats, port 0 has sent four frames. Even 8,400 cycles after the link returns, the count must still be four, with `tx_link_lost` latched on port 0 and `rx_link_lost` on port 1.

## From XSim to the optical cable

Neither testbench instantiates a CMAC, GTY/GTM transceivers or module management logic. On 13 December 2026, the OPT2 hardware passed near-end PMA loopback, but neither receiver achieved PCS block lock over the external OM4 cable. The internal loop bypasses the modules and fiber.

The later [D8 endurance test](../d8/README_EN.md) ran under different power-up conditions with both modules already initialized. The [development log](../docs/development/README_EN.md) covers reseating the fiber, swapping a module and tracking per-lane errors. See [board bring-up](../docs/bring-up/README_EN.md) for supply and `LPMode` checks.

## Licensing

The RTL and testbenches use [CERN-OHL-S-2.0](../LICENSES/CERN-OHL-S-2.0.txt). [Taxi](https://github.com/fpganinja/taxi) retains its upstream notices. See [NOTICE](../NOTICE.md).
