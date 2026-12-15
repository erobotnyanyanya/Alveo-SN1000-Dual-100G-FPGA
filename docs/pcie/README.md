# SN1000 单槽双端点 · PCIe 3.0 x16 → 4.0 x8 × 2

## [English · Dual PCIe x8 in One Slot →](README_EN.md)

[项目首页](../../README.md) · [开发日志](../development/) · [顶层 RTL](../../d8/p9/src/open_nic_shell.sv) · [上机记录](../../d8/results/host-links.txt)

早期方案在一套 QDMA 上开两个 PF，按 PF 编号选光口。两个口往主机搬数据时还得挤同一条 Gen3 x16。两个 100G 口一起收包要 200 Gb/s，这条链路单向只有约 126 Gb/s。

[DS989 表 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)和 [AMD 产品页](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)还列了单路 Gen4 x8。每条 lane 快了一倍，用的 lane 却少了一半，总带宽没变。既然插槽还剩八条 lane，我就把另一个 PCIe 硬核也用上，两个光口各接一个端点。

## 两条 x8 接主机，另有一条 x8 留给 Arm

```mermaid
flowchart LR
    A["QSFP2 · GTM"] <--> B["CMAC0"] <--> C["QDMA 0 · X0Y1"]
    D["QSFP1 · GTY"] <--> E["CMAC1"] <--> F["QDMA 1 · X0Y0"]
    subgraph host["主机插槽 · x8+x8"]
        G["PCIe x8 · 0–7"]
        H["PCIe x8 · 8–15"]
    end
    C <--> G
    F <--> H
    I["FPGA · d8_arm"] <-.-> J["板载 Arm · 预留<br/>PCIe x8 · 16–23"]
    classDef core fill:#e4f3f0,stroke:#288578,color:#133c35
    classDef arm fill:#fff3d6,stroke:#c08d30,color:#624211,stroke-dasharray:5 3
    class C,F core
    class I,J arm
```

图中数字对应 [顶层 PCIe 收发总线](../../d8/p9/src/open_nic_shell.sv) 的下标。实线走主机插槽，虚线是独立的板内连接。

| 接口 | FPGA 侧 | 总线下标 | 参考时钟 | 复位 |
|---|---|---|---|---|
| QSFP2 | CMAC0 → [主机端点 0](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host0_au45n.tcl) · X0Y1 | [7:0] | refclk[0] | 插槽 PERST# |
| QSFP1 | CMAC1 → [主机端点 1](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host1_au45n.tcl) · X0Y0 | [15:8] | refclk[1] | 插槽 PERST# |
| 板载 Arm | d8_arm · 预留 | [23:16] | refclk[2] | 独立复位 |

板载 Arm 的 x8 不占主机插槽的 16 条 lane，也不计入主机带宽。顶层保留了接口，Arm 侧还没开始开发。先做完双 QSFP28 和 Windows 驱动，再接着做 Arm。

每个主机端点各有一套 QDMA，都是 PF0、本地队列 0。驱动先选设备，再选队列。每路 AXI-Stream 为 512 位、250 MHz，按每拍全有效算是 128 Gb/s。两路可以[单独启停、排空](../../d8/p9/src/utility/d8_path_epoch.sv)，但拉低插槽 PERST# 会把两边一起复位。

## 同向带宽怎么算

Gen3 每条 lane 跑 8 GT/s，Gen4 跑 16 GT/s。下表按链路宽度 × 每条 lane 的速率 × 128/130 计算，只扣线路编码开销。TLP 包头、链路层开销和 DMA 效率还会影响实测值。

| 主机侧连接 | 每条链路 | 同方向合计 | 两口同时接收时 |
|---|---:|---:|---|
| 原厂 Gen3 x16 | 126.0 Gb/s | 126.0 Gb/s | 两口共享一条链路 |
| 原厂单路 Gen4 x8 | 126.0 Gb/s | 126.0 Gb/s | 两口共享一条链路 |
| D8 协商到双 Gen3 x8 | 63.0 Gb/s | 126.0 Gb/s | 每口只有约 63.0 Gb/s |
| D8 目标双 Gen4 x8 | 126.0 Gb/s | 252.1 Gb/s | 每口各有约 126.0 Gb/s |

一口发、一口收，流量分摊到 PCIe 上下行。两个口同时收进主机，或者同时从主机发出，才会把 200 Gb/s 压在同一方向。拆成两路 Gen3 x8 后，单向合计仍是 126 Gb/s。要到 252.1 Gb/s，两路都得协商到 Gen4 x8。

## 第一次上机只认出一个设备

把 BIOS 里对应插槽改成 x8+x8，重启后 Windows 才看到两个端点。[工程配置](../../d8/results/project.txt)里两端最高都是 Gen4 x8，[这台机器](../../d8/results/host-links.txt)上跑到的是双 Gen3 x8。下表地址由主机当次分配，换机器或插槽后要重新核对。

| 当次枚举地址 | 挡板光口 | 端点能力 | 实际协商 |
|---|---|---|---|
| 65:00.0 | QSFP1 | Gen4 x8 | Gen3 x8 |
| 66:00.0 | QSFP2 | Gen4 x8 | Gen3 x8 |

下一轮换支持 Gen4 和 x8+x8 拆分的平台，先看两边的协商速率和宽度，再让两口同时往主机收包，对照两端 DMA 完成量、主机实收字节和丢包计数。[双口一小时烤机](../../d8/results/endurance_verified.txt)时主机通路关闭，200 Gb/s 主机收包还没实测。
