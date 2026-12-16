# Windows QDMA · Offline descriptor and streaming ring tests

**[中文 →](README.md)** · [Project home](../../README_EN.md) · [PCIe topology](../../docs/pcie/README_EN.md) · [Development log](../../docs/development/README_EN.md) · [D8 baseline](../../d8/README_EN.md)

The port map in [example.c](example.c) predates D8. Both physical functions shared one host QDMA core on a single Gen3 x16 link. D8 gives each port its own PCIe endpoint and QDMA core. **Select the endpoint first.** A lookup keyed by PF and QID alone would identify both D8 ports as the same queue.

| Front panel | Legacy host QDMA | D8 endpoint | D8 local queue |
|---|---|---|---|
| QSFP2 | PF0, base QID 0 | PORT 0, X0Y1 | PF0 / QID 0 |
| QSFP1 | PF1, base QID 64 | PORT 1, X0Y0 | PF0 / QID 0 |

The [D8 top level](../../d8/p9/src/open_nic_shell.sv) targets Gen4 x8 on each link. Both trained at Gen3 x8 on the test host.

## Reading the legacy example

[onic_rss_entry()](onic_abi.c) returns both the value stored in the RSS table and the queue ID seen by the shared QDMA core. The table holds a relative index, `index % count`. Hardware adds the PF's queue base, `pf * 64`, after lookup. With one queue per PF, both tables contain zeros, yet traffic from QSFP1 goes to QID 64.

Keep the example's QCONF, RSS and switch offsets out of D8 register accesses. The overlap at BAR2 offset `0x1000` is particularly easy to miss. The example prints `QCONF[1000]=00000001` for a single queue at base zero. The [D8 read mux](../../d8/p9/src/utility/d8_endpoint.sv) returns 1 at that offset when the path is enabled and 0 when disabled.

The legacy planners only compute register values in memory. `onic_plan_host` places QCONF at `0x1000` for PF0 and `0x2000` for PF1. The P2P switch block at `0x100000` in `onic_plan_p2p` selects between host and Arm paths. D8 routes each host endpoint directly to its port and exposes endpoint controls at `BAR2 + 0x5000` on each device.

## Running the tests

Run both scripts from this directory in PowerShell with the Visual Studio x64 C++ build tools installed. The scripts locate MSVC with `vswhere.exe`, run `VsDevCmd.bat` and place build products under `out/`. All inputs are synthetic. No board or driver is required.

~~~powershell
.\test.cmd
.\test_ring.cmd
~~~

### Descriptor layout and RSS

[test.cmd](test.cmd) builds the [C17 tests](test_abi.c) with `/TC /std:c17 /W4 /WX` and runs the example after `PASS OpenNIC ABI`. Only the fixed-size byte arrays in [onic_abi.h](onic_abi.h) describe the wire format. The 1,514-byte receive reported by the example comes from decoding a hand-built completion entry.

The RSS sweep covers 32,768 combinations across two legacy build IDs, two PFs, 64 queue counts and 128 table indices. Separate checks cover 1,455 TX lengths, 1,459 RX lengths and QIDs 0 through 511. The QID sweep exercises the codec independently of the example's queue allocation.

[The codec](onic_abi.c) reads and writes little-endian fields explicitly. Both descriptor builders reject address zero and any DMA span whose last byte would overflow a 64-bit address.

| Record | Bytes | Layout and checks |
|---|---:|---|
| H2C descriptor | 16 | `onic_tx_desc` stores the frame length (64–1,518 bytes) in both metadata bits 15–0 and QDMA LEN bits 47–32. The DMA address occupies the upper eight bytes. |
| C2H descriptor | 8 | `onic_rx_desc` stores the address alone. The caller must supply at least 1,518 bytes. The queue context sets the hardware buffer size. |
| RX completion | 8 | `onic_rx_decode` checks color and error in byte 0, matches the low 11 bits of bytes 2–3 against the expected QID, then checks the length in bytes 4–5 against both the post-FCS range (60–1,518 bytes) and buffer capacity. Bytes 6–7 hold the packet ID. Failed decodes leave the output untouched. |

### Ring wrap and buffer ownership

[test_ring.cmd](test_ring.cmd) first compiles [onic_abi.c](onic_abi.c) and [ring.c](ring.c) with MSVC's `/kernel /Zl /c` flags. That step stops at object files. The [ring tests](test_ring.c) run in user space against the [ring API](ring.h).

The last entry in each ring holds writeback status. One more slot stays empty to distinguish full from empty. A descriptor ring therefore wraps at `entries - 1` and holds at most `entries - 2` outstanding descriptors. RX also reserves space for completions, limiting outstanding buffers to `min(entries - 2, cmpl_entries - 2)`.

Consider an eight-entry descriptor ring and a five-entry completion ring. RX can post three buffers at once. As software reaps and replenishes them, the fourth completion advances the RX descriptor cursor to 4 but wraps the completion cursor to 0 and flips the expected color from 1 to 0. The test runs 70,000 TX/RX pairs for each pair of wrap moduli `(2, 2)`, `(7, 4)` and `(512, 513)`. Look for `PASS offline ST rings` after 210,000 pairs and seven fatal error cases.

### Reclaiming a buffer

TX reads the descriptor consumer index (`cidx`, bytes 2–3 of the eight-byte writeback record). RX reads the completion producer index (`pidx`, bytes 0–1), then checks the color in the completion itself. A stale color returns `ONIC_NOT_READY` from the decoder and `RING_WAIT` from the ring API. Neither RX cursor advances.

Each post checks the requested DMA span against outstanding TX and RX spans within this queue pair. With space available, an overlap returns `RING_BUSY`. Only a successful reap returns ownership to the caller.

An index outside the ring or beyond posted work returns `RING_BAD_STATUS`. A completion with an RX error, wrong QID or invalid length returns `RING_BAD_PACKET`. The first failure stays in `stop_reason`. Subsequent valid post and reap calls in either direction return `RING_STOPPED`, leaving outstanding buffers accounted for.

This stop is local to the CPU model. The tests do not map DMA buffers, issue memory barriers, ring doorbells, handle interrupts or drain hardware queues. See the [development log](../../docs/development/README_EN.md) for EQDMA register checks and KMDF tests on the card.

Licensed under [Apache-2.0](../../LICENSES/Apache-2.0.txt). See [NOTICE](../../NOTICE.md) for attribution.
