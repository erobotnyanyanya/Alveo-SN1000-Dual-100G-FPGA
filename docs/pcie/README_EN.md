# SN1000 PCIe topology · Two x8 endpoints in one x16 slot

[中文](README.md) · [Project home](../../README_EN.md) · [Development log](../development/README_EN.md) · [Top-level RTL](../../d8/p9/src/open_nic_shell.sv) · [Host link status](../../d8/results/host-links.txt)

Two physical functions gave the driver a way to select a port, but both PFs still shared one QDMA instance and one Gen3 x16 link. That link carries about 126 Gb/s per direction after line coding. Two 100G ports receiving into host memory need 200 Gb/s in the same direction.

The other configuration in [DS989 Table 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) and the [AMD specifications](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) uses Gen4 x8. That leaves eight lanes unused. D8 connects those lanes to a second PCIe block and assigns one endpoint to each port.

## Lane allocation

[![SN1000 dual 100GbE, two Gen4 x8 host endpoints tested at Gen3 x8 and a reserved Arm x8 link](sn1000-pcie.png)](sn1000-pcie.svg)

The numbers are indices into the FPGA's PCIe RX and TX buses. Only the two solid paths connect to the host slot. The dashed path is a separate on-board x8 interface reserved for Arm. Work on the Arm side will start after dual QSFP28 and Windows driver bring-up.

| Interface | FPGA path | Bus slice | Reference clock | Reset |
|---|---|---|---|---|
| QSFP2 | CMAC0 → [Host 0](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host0_au45n.tcl) · X0Y1 | [7:0] | refclk[0] | Slot PERST# |
| QSFP1 | CMAC1 → [Host 1](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host1_au45n.tcl) · X0Y0 | [15:8] | refclk[1] | Slot PERST# |
| Onboard Arm | d8_arm · reserved | [23:16] | refclk[2] | Dedicated |

Both host endpoints expose PF0 and local queue 0. The driver selects the PCIe device before the queue. Each QDMA has a 512-bit AXI-Stream interface running at 250 MHz, or 128 Gb/s with every byte valid on every cycle. Software can [stop and drain](../../d8/p9/src/utility/d8_path_epoch.sv) each path independently. Slot PERST# resets both endpoints.

## One-way bandwidth

Multiply the lane count by 8 GT/s for Gen3 or 16 GT/s for Gen4, then by 128/130 for line coding. These figures exclude the Arm link and precede transaction headers, link traffic and DMA overhead.

| Host connection | Per link | Aggregate in one direction |
|---|---:|---:|
| AMD Gen3 x16 | 126.0 Gb/s | 126.0 Gb/s |
| AMD single Gen4 x8 | 126.0 Gb/s | 126.0 Gb/s |
| D8 at the negotiated Gen3 x8×2 | 63.0 Gb/s | 126.0 Gb/s |
| D8 target Gen4 x8×2 | 126.0 Gb/s | 252.1 Gb/s |

One port transmitting while the other receives uses opposite PCIe directions. Simultaneous RX on both ports puts both streams in the same direction. Bifurcating a Gen3 slot leaves the aggregate bandwidth unchanged. Both links need Gen4 x8 to reach the 252.1 Gb/s figure.

## Host enumeration

If Windows only sees one endpoint, check the bifurcation setting for that specific slot. On the test machine, both devices appeared after I selected x8+x8 in the BIOS and rebooted. The [build report](../../d8/results/project.txt) gives the endpoint capabilities. The [Windows snapshot](../../d8/results/host-links.txt) records the negotiated links. PCI addresses apply to this boot only.

| Address | Front panel | Capability | Negotiated |
|---|---|---|---|
| 65:00.0 | QSFP1 | Gen4 x8 | Gen3 x8 |
| 66:00.0 | QSFP2 | Gen4 x8 | Gen3 x8 |

The next test requires a Gen4 host with x8+x8 bifurcation. Check speed and width on each link, then compare DMA completions, byte counts in host memory and drops with both ports receiving concurrently. The [hour-long optical test](../../d8/results/endurance_verified.txt) ran with host DMA disabled. Sustained 200 Gb/s host RX is still untested.
