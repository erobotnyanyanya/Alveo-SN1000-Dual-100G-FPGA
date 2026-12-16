# C3 / P5 · RTL from the early dual-PF design

**[中文说明 →](README.md)** · [Project home](../README_EN.md) · [PCIe topology](../docs/pcie/README_EN.md) · [Development log](../docs/development/README_EN.md) · [D8 baseline](../d8/README_EN.md)

On 14 December 2026, C3 still mapped the two ports to separate physical functions on one host QDMA instance. Both functions shared a Gen3 x16 link. Receiving at 100 Gb/s on both ports would put 200 Gb/s in one PCIe direction, well beyond the link’s roughly 126 Gb/s ceiling. [D8](../d8/README_EN.md) moved to two independent x8 endpoints.

**C3 reached place and route but never ran on a card.** These three files came from the P5 source snapshot. Building a bitstream would also require the surrounding OpenNIC Shell, vendor IP and board constraints. The [optics test script](../optics/test.py) includes these files in the `xvlog` compile step. It elaborates only the optics testbenches. The QDMA clock crossings and external reset timing were never verified on C3 hardware.

## What the receive guard accepts

[`n6_rx_limit.sv`](n6_rx_limit.sv) sees 64 bytes per beat. The CMAC strips the four-byte FCS, so a minimum-size Ethernet frame arrives with 60 valid bytes. The `beats` counter counts valid beats preceding the current one. The combinational `reject` output applies only while `valid` is high.

| Beat | Acceptance rule |
|---|---|
| Non-final | All 64 bytes valid and fewer than 23 preceding beats |
| First and final | All bits of `keep[59:0]` set |
| Final, beats 2–23 | `keep[0]` set |
| Beat 24 (`beats==23`) | `last` asserted, `keep[0]` set and `keep[63:46]` clear |
| Beat 25 or later | Always rejected |

The last beat can contribute at most 46 bytes after 23 full beats, for **1,518 bytes after FCS removal**. The guard relies on the CMAC packing valid bytes contiguously from lane zero. A final mask of `0x5` on the second beat passes despite the hole at bit 1. Check that assumption before reusing the guard with a different AXI-Stream source.

## Reading counters when the MAC clock stops

[`n6_monitor.sv`](n6_monitor.sv) keeps 32-bit counters in the MAC clock domain for total, corrected and uncorrectable RS-FEC codewords, FCS errors, symbol errors on four lanes, TX and RX frames and good RX frames. TX underflow and overflow are sticky flags. A shell `mac_reset` clears the counters and flags. Local `rx_reset` and `tx_reset` pause updates in their respective directions.

The default interval is 16,113,281 MAC cycles, about 50 ms at 322.265625 MHz. Once the previous handshake has finished, the monitor can send another 13-word snapshot over `xpm_cdc_handshake`. The AXI-Lite side latches all 13 words and advances `version` on arrival.

With `aclk` running and the bus out of reset, reads can still complete after `mac_clk` stops. They return the last snapshot, which may be stale. Version zero means no snapshot has arrived since the AXI-Lite reset. Read the version before and after a multiword sample and retry if it changed. Writes to this module return `SLVERR` (`2'b10`).

## Resetting the second QDMA clock domain

The `arm_clk` name in [`n6_arm_reset.sv`](n6_arm_reset.sv) refers to the second QDMA clock domain. Arm software and the application datapath were still pending in both C3 and D8.

The request and acknowledgement each cross a three-stage `xpm_cdc_single` synchronizer. The handshake returns both signals to zero before reporting completion.

1. Sampling `host_rstn` low clears `host_done`. The host raises `req` when idle. A single `pending` bit combines requests received while busy into one follow-up reset.
2. The destination pulses `arm_rstn` low for one `arm_clk` cycle. The previous reset may have left `arm_done` high. The state machine therefore waits for a fresh low in `WAIT_LOW` and a subsequent high in `WAIT_HIGH`.
3. On entry to `FLUSH`, the destination clears `guard`. It increments the counter for ten clocks and asserts `ack` on the following clock. The `S_FLUSH` mentioned in the source comment belongs to the downstream `generic_reset` block.
4. The host drops `req` on receipt of the acknowledgement. The destination then drops `ack`. Once the synchronized acknowledgement returns low, the host either issues the pending request or asserts `host_done`. A stalled destination clock cannot be bypassed to complete an outstanding reset.

## License

The C3 sources use [Apache-2.0](../LICENSES/Apache-2.0.txt). See [NOTICE](../NOTICE.md) for attribution.
