# D8S1 / P10 · Both MAC clocks running, neither receiver locked

**[中文说明 →](README.md)** · 16 December 2026 JST · [Project home](../README_EN.md) · [D8 baseline](../d8/README_EN.md) · [Board bring-up](../docs/bring-up/README_EN.md) · [Development log](../docs/development/README_EN.md) · [D8S2](../d8s2/README_EN.md)

[D8 ran both ports at 100 Gb/s for over an hour](../d8/results/endurance_verified.txt) on the bench carrier. Back in the Windows host, both PCIe endpoints enumerated and both CMAC clocks were running. Yet [30 seconds of polling](../d8/results/host-optics.txt) turned up no PCS block lock and no received FEC codewords on either port.

On the bench, both modules had already been asked to leave low-power mode. The carrier kept them powered through FPGA reloads. D8 could report link status over BAR2, but it had no readout of the cage control pins after a host power cycle. D8S1 added one. **Both cages had power enabled and reset released, with a module present and LPMode high.**

## Reading the cage pins

P10 retains both CMACs and both host endpoints. Of the [100 public P9 inputs](../d8/p9/manifest.json), 98 have matching SHA-256 digests. This directory carries the other two source files.

- [d8_management.sv](src/d8_management.sv) keeps SysMon and the 50 MHz clock. A JTAG AXI window called `GPR1` (ID `0x47505231`) replaces the FPGA-side CMS serial master. The UART runs at 115200 baud, 8E1.
- [n6_config.tcl](script/n6_config.tcl) sets JTAG `USERCODE` to `0x44385331`. The build field (`12150130`) and host BAR2 layout match D8. Use JTAG to tell the builds apart.

The transmitter stays idle at startup and during AXI reads. Once the UART has been quiet long enough, a single full-word write to GPR1 offset `0x100` supplies a local key and selects one of five fixed queries. The block accepts up to 24 requests per reset. All five read controller state. None can write module GPIOs or drive `LPMode` low.

Replacing the serial master changed the startup handshake and polling sequence. The pin readings below belong to this D8S1 boot. There is no corresponding trace from the earlier D8 failure.

The top-level build instructions target D8. Substituting these files would conflict with the P9 input hashes and expected image ID. D8S1 used a separate implementation and verification flow.

## Flash readback and startup

| Check | Result |
|---|---|
| Post-route timing | WNS +0.019 ns, WHS +0.007 ns. Eighteen Critical CDC findings remain open for review. |
| FPGA configuration flash | Programming and verification completed at 05:27 JST. An independent 40 MiB readback matched the payload for 37,099,604 bytes and the original contents for the remaining 4,843,436 bytes. Controller firmware was unchanged. |
| Power | The host was off for about 30 seconds **with AC connected**. The FPGA loaded from flash without a manual JTAG reload. This run did not test repeated starts after AC removal. |
| Configuration and rails | `USERCODE=0x44385331`, `DONE=1`, `EOS=1`, no configuration CRC errors. VCCINT measured 0.847–0.850 V. The last junction temperature reading was 50.2 °C. |
| Windows | Both endpoints trained at Gen3 x8. The read-only diagnostic driver (0.8.0.0) reported Code 0 on both. No WHEA events appeared from 05:35:24 to 05:43:43 JST. The driver exposed no network interface. DMA stayed off. |

## Seven replies and two separate captures

The first query returned controller firmware version `3.0.5.1000`. A GPIO read on each cage came next, followed by a CMS pin read on each and a repeat of both GPIO reads. All seven replies passed framing and checksum checks. Port names follow the front-panel labels.

| Reading | QSFP1 | QSFP2 |
|---|---:|---:|
| GPIO, first → last | `0x9C → 0x9C` | `0x9C → 0x9C` |
| CMS pins | `0x07` | `0x07` |
| Module present, power enabled, reset released | Yes | Yes |
| Active overcurrent indication | None | None |
| `LPMode` | High | High |
| CMAC clock | 322.2656 MHz | 322.2656 MHz |
| 31 samples per port over 30.009 s | Local fault, PCS 0/20, no FEC alignment | Local fault, PCS 0/20, no FEC alignment |
| FEC codewords received in that interval | 0 | 0 |
| RX reset activity clusters in a separate 12 s trace | 15 | 16 |

None of the 20 PCS virtual lanes showed block lock in any sample. With no codewords to count, the zero readings tell us nothing about BER. The denser 12-second capture groups changes in sampled RX reset state. Several hardware pulses could fall between samples, so the group counts cannot give exact pulse totals.

## Following up on LPMode

A high pin requests low power. Module settings can override that request. This run did not read module byte 93 or measure supply current or optical output. It left both the actual power state and the cause of the link failure open.

After an offline comparison of the per-cage requests with earlier UART captures, [D8S2 / P11](../d8s2/README_EN.md) took the next step. Its sequencer checks module identity, temperature, voltage and power controls before lowering LPMode and reading the pins back. PCS lock, FEC alignment and advancing codeword counters provide separate checks on the receivers.

Licensed under [Apache-2.0](../LICENSES/Apache-2.0.txt). See [NOTICE](../NOTICE.md).
