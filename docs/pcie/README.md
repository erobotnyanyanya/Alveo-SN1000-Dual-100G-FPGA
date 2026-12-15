# D8 · 自研双 Gen4 x8 方案 / Custom dual Gen4 x8 design

[中文](#中文) · [English](#english) · [D8 RTL](../../d8/p9/src/open_nic_shell.sv) · [Host test](../../d8/results/host-links.txt)

## 中文

### 一个插槽，能不能让两个光口各走一半？

[Xilinx DS989 表 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)和 [AMD 产品页](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)列出的主机接口是 **Gen3 x16 或单路 Gen4 x8**。Gen4 每条 lane 的速率翻倍，使用的 lane 数也减半，所以两种原厂模式的单向带宽上限相同。早期双 PF 设计选用了 Gen3 x16，两个功能共享一条链路。换成单路 Gen4 x8，仍然无法同时把两口的 200 Gb/s 流量送进主机。

我当时冒出一个念头：**既然单路 Gen4 x8 只需要八条 lane，能不能用另外八条再做一个端点，让两个光口各走一条 Gen4 x8？**

这就是我为 D8 设计的双端点方案。主板将一个 x16 插槽拆为 x8+x8，FPGA 内的两个 PCIe 硬核各带一个光口。上述原厂规格没有列出这种组合。

### 为什么拆成两半反而有机会更快？

关键在于每条 lane 的速率。下表按 lane 数 × 每秒传输次数 × 128/130 计算单方向带宽，只扣除线路编码开销。事务头、链路层开销和 DMA 效率还会影响实际吞吐。

| 主机侧连接 | 每条链路 | 同方向合计 | 两口同时接收时 |
|---|---:|---:|---|
| 原厂 Gen3 x16 | 126.0 Gb/s | 126.0 Gb/s | 两口共享一条链路 |
| 原厂单路 Gen4 x8 | 126.0 Gb/s | 126.0 Gb/s | 两口共享一条链路 |
| D8 协商到双 Gen3 x8 | 63.0 Gb/s | 126.0 Gb/s | 每口只有约 63.0 Gb/s |
| D8 目标双 Gen4 x8 | 126.0 Gb/s | 252.1 Gb/s | 每口各有约 126.0 Gb/s |

如果主机从一个口发、另一个口收，PCIe 上行和下行可以各承担一份流量。真正考验同向带宽的是两个口同时收进主机，或者同时从主机发出。双 Gen4 x8 给这两种负载留出了协议开销的空间。**只有链路升到 Gen4，拆分才带来表中的带宽增益。**

### FPGA 里改了什么？

~~~text
                        SN1000 / D8
QSFP2 ↔ CMAC0 ↔ Host0 / PF0 ↔ X0Y1 ↔ lanes  0–7  ↔ host x8 A
QSFP1 ↔ CMAC1 ↔ Host1 / PF0 ↔ X0Y0 ↔ lanes  8–15 ↔ host x8 B
                                                        ↑
                                              one x16 slot, x8+x8
~~~

- [顶层 RTL](../../d8/p9/src/open_nic_shell.sv) 将插槽的 16 条 lane 分成两组，各接一个参考时钟。两个主机端点各接一个光口。FPGA 到板载 Arm 另留了一条 PCIe x8，不占插槽的 16 条 lane。Arm 侧还没开始开发，排在双 QSFP28 和 Windows 驱动之后。
- [端点 0](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host0_au45n.tcl) 和 [端点 1](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host1_au45n.tcl) 各生成一套 QDMA。两边都有自己的 PF0 和本地队列 0。旧方案通过 PF 编号选口，D8 需要先识别端点。
- 每路使用 512 位、250 MHz 的 AXI Stream，原始数据宽度乘频率得到 128 Gb/s。两路的[启停与排空逻辑](../../d8/p9/src/utility/d8_path_epoch.sv)分别工作。两个端点仍共用插槽 PERST#，物理插槽复位会影响两边。

### 从一个设备到两个设备

首次在这台 Windows 主机上启动时，只看到了一个 PCIe 设备。将主板 BIOS 中对应插槽的拆分方式调整为 x8+x8，重启后两条通路都出现了。这个结果验证了单卡双端点可以被主机分别识别。主板的拆分配置和 FPGA 的端点设计必须匹配。

| 当次枚举地址 | 挡板光口 | 端点能力 | 实际协商 |
|---|---|---|---|
| 65:00.0 | QSFP1 | Gen4 x8 | Gen3 x8 |
| 66:00.0 | QSFP2 | Gen4 x8 | Gen3 x8 |

[工程检查](../../d8/results/project.txt)确认了两个 Gen4 x8 端点配置。[Windows 记录](../../d8/results/host-links.txt)确认两路实际都协商为 Gen3 x8。枚举地址由主机分配，在其他机器上可能变化。

下一步需要在支持 Gen4 和 x8+x8 拆分的主机上，逐端确认协商速率，再同时记录两个端点的 DMA 完成量、主机收到的字节数和丢包计数。[双口一小时光测](../../d8/results/endurance_verified.txt)期间主机数据通路关闭，因此 200 Gb/s 主机接收仍是待验证目标。

## English

### Could each port take half the slot?

[Table 1 in Xilinx DS989](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) and the [AMD product page](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) list **Gen3 x16 or a single Gen4 x8** for the host connection. Gen4 doubles the rate per lane but uses half as many lanes in this configuration. Both options have the same one-way bandwidth ceiling. My early dual-PF design used Gen3 x16. Moving to one Gen4 x8 link would still leave too little bandwidth for simultaneous 100GbE reception on both ports.

I had a thought. **If one Gen4 x8 endpoint needs only eight lanes, could the other eight serve a second endpoint so each optical port gets its own link?**

I implemented this in D8 using two FPGA PCIe blocks and x8+x8 bifurcation on the motherboard. This dual-endpoint arrangement goes beyond the host configurations listed in those specifications.

### Where does the extra bandwidth come from?

These one-way ceilings use lane count × transfer rate × 128/130. Transaction headers, link traffic and DMA overhead reduce useful throughput further.

| Host connection | Per link | Aggregate in one direction |
|---|---:|---:|
| AMD Gen3 x16 | 126.0 Gb/s | 126.0 Gb/s |
| AMD single Gen4 x8 | 126.0 Gb/s | 126.0 Gb/s |
| D8 at the negotiated Gen3 x8×2 | 63.0 Gb/s | 126.0 Gb/s |
| D8 target Gen4 x8×2 | 126.0 Gb/s | 252.1 Gb/s |

Sending on one port and receiving on the other uses opposite PCIe directions. Both ports receiving into host memory at once puts the traffic in the same direction. **Bifurcation gives the ports independent links. Gen4 doubles the rate per lane.** At Gen4 each port has its own roughly 126 Gb/s budget before protocol overhead.

### How D8 implements it

The [top level](../../d8/p9/src/open_nic_shell.sv) connects QSFP2 to X0Y1 on lanes 0–7 and QSFP1 to X0Y0 on lanes 8–15. The two groups use separate reference clock inputs. The FPGA has a separate x8 connection reserved for the onboard Arm processor. It uses none of the 16 slot lanes. Arm development will follow dual-port QSFP28 and Windows driver bring-up.

[Host 0](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host0_au45n.tcl) and [Host 1](../../d8/p9/src/qdma_subsystem/vivado_ip/d8_host1_au45n.tcl) each have a QDMA instance, PF0 and local queue 0. Software identifies the endpoint first because both functions have the same PF number. Each 512-bit AXI stream at 250 MHz has a raw capacity of 128 Gb/s. [Start and drain control](../../d8/p9/src/utility/d8_path_epoch.sv) is local to each path. Slot PERST# still resets both endpoints.

### What happened on the host?

Windows initially showed just one device. After I set the slot to x8+x8 in the motherboard BIOS and rebooted, both endpoints appeared. On this boot, 65:00.0 mapped to QSFP1 and 66:00.0 to QSFP2. Addresses can change across hosts.

The [project checks](../../d8/results/project.txt) confirm two Gen4-capable x8 endpoints. The [host snapshot](../../d8/results/host-links.txt) shows two negotiated Gen3 x8 links. The next test needs a Gen4 host with x8+x8 bifurcation, negotiated speed and width for both endpoints, and simultaneous measurements of DMA completions, host bytes and drops. Host paths were disabled during the [one-hour optical run](../../d8/results/endurance_verified.txt). Sustained 200 Gb/s host RX remains unverified.
