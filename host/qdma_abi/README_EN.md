# Windows QDMA ABI and ring tests

**[中文 →](README.md)** · [Project home](../../README_EN.md) · [PCIe topology](../../docs/pcie/README_EN.md) · [D8 baseline](../../d8/README_EN.md)

The port map in [example.c](example.c) predates D8. Both physical functions shared one host QDMA core on a single Gen3 x16 link. D8 gives each port its own PCIe endpoint and QDMA core. **Select the endpoint first.** A lookup keyed by PF and QID alone would identify both D8 ports as the same queue.

| Front panel | Legacy host QDMA | D8 endpoint | D8 local queue |
|---|---|---|---|
| QSFP2 | PF0, base QID 0 | PORT 0, X0Y1 | PF0 / QID 0 |
| QSFP1 | PF1, base QID 64 | PORT 1, X0Y0 | PF0 / QID 0 |

The [D8 top level](../../d8/p9/src/open_nic_shell.sv) targets Gen4 x8 on each link. Both trained at Gen3 x8 on the test host.

## Reading the legacy example

[onic_rss_entry()](onic_abi.c) returns both the value stored in the RSS table and the queue ID seen by the shared QDMA core. The table holds a relative index, `index % count`. Hardware adds the PF's queue base, `pf * 64`, after lookup. With one queue per PF, both tables contain zeros, yet traffic from QSFP1 goes to QID 64.

Keep the example's QCONF, RSS and switch offsets out of D8 register accesses. The overlap at BAR2 offset `0x1000` is particularly easy to miss. The example prints `QCONF[1000]=00000001` for a single queue at base zero. The [D8 read mux](../../d8/p9/src/utility/d8_endpoint.sv) returns 1 at that offset when the path is enabled and 0 when disabled.

## Running the tests

Run both scripts from this directory in PowerShell with the Visual Studio x64 C++ build tools installed. The scripts set up the compiler environment and place build products under `out/`. All inputs are synthetic. No board or driver is required.

~~~powershell
.\test.cmd
.\test_ring.cmd
~~~

### Descriptor layout and RSS

[test.cmd](test.cmd) builds the [C17 tests](test_abi.c) and runs the example after `PASS OpenNIC ABI`. Only the fixed-size byte arrays in [onic_abi.h](onic_abi.h) describe the wire format. The 1,514-byte receive reported by the example comes from decoding a hand-built completion entry.

The RSS sweep covers 32,768 combinations across two legacy build IDs, two PFs, 64 queue counts and 128 table indices. Separate checks cover 1,455 TX lengths, 1,459 RX lengths and QIDs 0 through 511. The QID sweep exercises the codec independently of the example's queue allocation.

### Ring wrap and buffer ownership

[test_ring.cmd](test_ring.cmd) first compiles [onic_abi.c](onic_abi.c) and [ring.c](ring.c) with MSVC's `/kernel` option. That step stops at object files. The [ring tests](test_ring.c) run in user space against the [ring API](ring.h).

A seven-slot descriptor ring paired with a four-slot completion ring forces the completion index to wrap while the descriptor index is still advancing. The test checks writeback indices, completion color and buffer ownership across 210,000 TX/RX pairs using three ring configurations. It also exercises seven fatal error cases. Look for `PASS offline ST rings`. DMA synchronization and queue drain on live hardware are outside this test.
