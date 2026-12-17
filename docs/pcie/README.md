# SN1000 单槽双端点架构 · PCIe 3.0 x16 → 4.0 x8 × 2

<a id="english"></a>**[English →](README_EN.md)** · [D8 基线](../../d8/) · [项目首页](../../README.md) · [开发日志](../development/) · [顶层 RTL](../../d8/p9/src/open_nic_shell.sv) · [上机记录](../../d8/results/host-links.txt) · [引脚与通道](../board/)

[C3](../../c3/) 在一套主机 QDMA 上开两个物理功能，按 PF0 和 PF1 区分光口。队列分开了，两个口往主机搬数据还得挤同一条 Gen3 x16。两口一起收包，约 200 Gb/s 的流量全压在 C2H 方向，单条链路的上限只有约 126 Gb/s。

[DS989 表 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)和 [AMD 产品页](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)还列了单路 Gen4 x8。每条 lane 快了一倍，用的 lane 却少了一半，总带宽没变。不过这回只用了半个插槽。剩下八条 lane 刚好能接到另一个 PCIe 硬核上，两个光口就能各走一路了。

## 两条 x8 接主机，另有一条 x8 留给 Arm

[![SN1000 双口 100G 架构图，主机双 Gen4 x8，当前实测双 Gen3 x8，板载 Arm 预留 x8](sn1000-pcie.png)](sn1000-pcie.svg)

图中编号对应[顶层 RTL](../../d8/p9/src/open_nic_shell.sv) 里 24 路 PCIe 收发总线的下标。实线走主机插槽，虚线留在板内。表中的 refclk 编号对应差分参考时钟 `pcie_refclk_p/n`。

| 接口 | FPGA 侧 | 总线下标 | 参考时钟 | 复位 |
|---|---|---|---|---|
| QSFP2（4 × GTM） | CMAC0 ↔ [主机端点 0](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host0_au45n.tcl) · `PCIE4C_X0Y1` | [7:0] | refclk[0] | 插槽 PERST# |
| QSFP1（4 × GTY） | CMAC1 ↔ [主机端点 1](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host1_au45n.tcl) · `PCIE4C_X0Y0` | [15:8] | refclk[1] | 插槽 PERST# |
| 板载 Arm | [d8_arm](../../d8/p9/src/d8_arm.sv) · [`PCIE4C_X0Y2`](../../d8/p9/src/qdma_subsystem/vivado_ip/qdma_no_sriov_1_au45n.tcl) | [23:16] | refclk[2] | 独立复位 |

表中按 IP 配置写作 `PCIE4C_X0Y*`。[网表检查脚本](../../d8/dual_x8/phy/review.tcl#L148-L151)核对原语 LOC 时用的是 `PCIE4CE4_X0Y*`。

板载 Arm 的 x8 不占主机插槽的 16 条通道，也不计入主机带宽。RTL 已经接上桥接逻辑，AXI-Lite 能返回设计标识和端口号。D8 没有接入 Arm 业务流量。

**驱动先选设备，再选队列。** 两个端点各有一套 QDMA 5.1，都只开 PF0，收发都用本地 QID 0。要找挡板上的 QSFP1，得选逻辑端口 1。主机枚举顺序可能变化，换机器或插槽后可读 [BAR2 + `0x500C`](../../d8/p9/src/utility/d8_endpoint.sv) 核对逻辑端口号。

每路 AXI-Stream 为 512 位、250 MHz，按每拍全有效算是 128 Gb/s，控制接口跑 125 MHz。两边各自[跟踪通路就绪和发送排空状态](../../d8/p9/src/utility/d8_path_epoch.sv)。两端均关闭 FLR，共用插槽 `PERST#`。主板拉低这根复位线，两边一起复位。

### 第二套 QDMA 接到哪儿

[AMD 的 U45N 产品页](https://www.amd.com/en/products/accelerators/alveo/u45n/a-u45n-p08g-pq-g.html)把两路 Gen4 x8 都列在主机接口一栏。[DS1014 框图](https://docs.amd.com/r/en-US/ds1014-u45n/Block-Diagram)里，FPGA 到 LX2162A 另走一条板内 Gen3 x8。这两处规格说的都是 U45N。

[OpenNIC Shell 的双 QDMA 示例](https://github.com/Xilinx/open-nic-shell/blob/940907fc99fc8d73dbea0028b3a23095a660a42a/src/open_nic_shell.sv)（940907f）一路接主机，一路接 Arm。D8S4 用了[三个 PCIe 硬核](../../d8/dual_x8/phy/review.tcl#L228-L254)。两路主机端点都上报 Gen4 x8 能力，实机都协商到 Gen3 x8。Arm 侧只做了几个寄存器的读响应，还没验证板内链路能否建起来。

<a id="d9-pf"></a>
### D9 Packet Fabric · PF1 接在哪条链路上

离线核对了三套 QDMA 的配置。主机侧两条链路各按 Gen4 x8 设计，每个端点只开 PF0，主机侧没有管理用的 PF1。双 PF 在第三套 QDMA 上，由 FPGA 向板载 LX2162A 提供 PF0 和 PF1。板内链路按 Gen3 x8 配置，实际协商速率和宽度还没测。

[D9 帧交换](../development/#d9-switch)一次只能选一种模式。主机直通、各口自环、双口交叉转发和 Arm 转发互斥，不能同时向主机和 Arm 分流。

[控制邮箱候选方案](../development/#d9-candidates)另设主机 PF1 和 Arm PF0 通信。这个主机 PF1 只在独立仿真里验证过，尚未合入 SW9。

## 同向带宽怎么算

Gen3 每条 lane 跑 8 GT/s，Gen4 跑 16 GT/s。下表按链路宽度 × 每条 lane 的速率 × 128/130 计算，只扣线路编码开销。TLP 包头、链路层开销和 DMA 效率还会影响实测值。

| 主机侧连接 | 每条链路 | 同方向合计 | 两口同时接收时 |
|---|---:|---:|---|
| 原厂 Gen3 x16 | 126.0 Gb/s | 126.0 Gb/s | 两口共享一条链路 |
| 原厂单路 Gen4 x8 | 126.0 Gb/s | 126.0 Gb/s | 两口共享一条链路 |
| D8 协商到双 Gen3 x8 | 63.0 Gb/s | 126.0 Gb/s | 每口只有约 63.0 Gb/s |
| D8 目标双 Gen4 x8 | 126.0 Gb/s | 252.1 Gb/s | 每口各有约 126.0 Gb/s |

一口发、一口收，流量分摊到 H2C 和 C2H。要测同向瓶颈，得让两个口同时往主机收包，或让主机同时往两个口发包。把 Gen3 x16 拆成两条 Gen3 x8，合计仍只有约 126.0 Gb/s。两条链路都协商到 Gen4 x8，同向上限才能翻倍到约 252.1 Gb/s。

## 第一次上机只认出一个设备

把 BIOS 里对应插槽改成 `x8+x8` 拆分（Bifurcation），重启后 Windows 才同时认出两个端点。[Vivado 工程记录](../../d8/results/project.txt)列的是配置上限，[主机链路快照](../../d8/results/host-links.txt)记录的是当次协商结果。

| 逻辑端口 | 挡板光口 | 端点能力 | 实际协商 |
|---|---|---|---|
| PORT 1 | QSFP1 | Gen4 x8 | Gen3 x8 |
| PORT 0 | QSFP2 | Gen4 x8 | Gen3 x8 |

[D8 双口一小时烤机](../../d8/results/endurance_verified.txt)用的是独立底板，主机 DMA 全程关闭。[D8S4 配合 KMDF 0.9.6.9](../development/#d8s4-clear-board) 在主机上分两轮传了 1,024 个短帧，两轮之间完成了双端排空和队列原地重建。

下一轮要在支持 Gen4 和 `x8+x8` 拆分的平台上先核对两路协商速率和宽度。再让两个口同时往主机收包，对照 DMA 完成量、主机实收字节和丢包计数。双 Gen4 x8 和主机持续 200 Gb/s 仍待实测。
