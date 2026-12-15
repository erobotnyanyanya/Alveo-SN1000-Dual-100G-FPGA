# SN1000 PCIe topology · Two x8 endpoints in one x16 slot

[中文](README.md) · [Project home](../../README_EN.md) · [Development log](../development/README_EN.md) · [Top-level RTL](../../d8/p9/src/open_nic_shell.sv) · [Host link status](../../d8/results/host-links.txt)

The first design put two PFs on one QDMA instance. They shared a Gen3 x16 link with about 126 Gb/s available in each direction. Receiving two 100G streams into host memory needs 200 Gb/s in one direction.

The other configuration in [DS989 Table 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) and the [AMD specifications](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) uses Gen4 x8. That leaves eight lanes unused. D8 connects those lanes to a second PCIe block and assigns one endpoint to each port.

## Lane allocation

```mermaid
flowchart LR
    A["QSFP2 · GTM"] <--> B["CMAC0"] <--> C["QDMA 0 · X0Y1"]
    D["QSFP1 · GTY"] <--> E["CMAC1"] <--> F["QDMA 1 · X0Y0"]
    subgraph host["Host slot · x8+x8"]
        G["PCIe x8 · 0–7"]
        H["PCIe x8 · 8–15"]
    end
    C <--> G
    F <--> H
    I["FPGA · d8_arm"] <-.-> J["Onboard Arm · reserved<br/>PCIe x8 · 16–23"]
    classDef core fill:#e4f3f0,stroke:#288578,color:#133c35
    classDef arm fill:#fff3d6,stroke:#c08d30,color:#624211,stroke-dasharray:5 3
    class C,F core
    class I,J arm
```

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

Windows initially found one device. After I enabled x8+x8 bifurcation for the slot in the BIOS and rebooted, both appeared. The [build report](../../d8/results/project.txt) gives the endpoint capabilities. The [Windows snapshot](../../d8/results/host-links.txt) records the negotiated links. PCI addresses apply to this boot only.

| Address | Front panel | Capability | Negotiated |
|---|---|---|---|
| 65:00.0 | QSFP1 | Gen4 x8 | Gen3 x8 |
| 66:00.0 | QSFP2 | Gen4 x8 | Gen3 x8 |

The next test requires a Gen4 host with x8+x8 bifurcation. Check speed and width on each link, then compare DMA completions, byte counts in host memory and drops with both ports receiving concurrently. The [hour-long optical test](../../d8/results/endurance_verified.txt) ran with host DMA disabled. Sustained 200 Gb/s host RX is still untested.
