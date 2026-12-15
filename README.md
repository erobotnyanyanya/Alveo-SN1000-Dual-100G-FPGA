# Alveo SN1000 · Dual 100GbE FPGA

个人独立开发，GPT-6.3 Astra 辅助 · A solo project developed with assistance from GPT-6.3 Astra

[中文](#中文) · [English](#english) · [踩坑记 / Bring-up notes](docs/bring-up/) · [眼图 / Eye scans](docs/development/eye2/receivers.png) · [开发实录](docs/development/) · [Engineering diary](docs/development/#english) · [D8 RTL](d8/p9/src/open_nic_shell.sv) · [Build](#build-d8) · [Test records](d8/results/) · [ADK2](hardware/adk2-2l/)

## 自研 FPGA 实测双口 100G · Dual 100GbE on a custom FPGA design

> The card currently supports a 1x100GbE network configuration via Port 1 only.
>
> — Xilinx, [Alveo SN1000 SmartNICs Data Sheet · DS989 v1.4 · 2022-04-22 · p. 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=1)

**2022 年，Xilinx 只列出 Port 1 的单口 100GbE 配置。我用自研的 D8 FPGA 设计，让两个口同时满载超过一小时。**

我用一根 OM4 光纤直连同一张 SN1000 的两个光口，由 FPGA 发包并逐帧校验。两个方向各约 100 Gb/s，同时满载至少 **3,604.983 秒**。每方向 55 亿帧，合计 **110 亿帧**，内容错误和 FCS 错误均为零。测试期间主机数据通路关闭。[查看实测计数](d8/results/endurance_verified.txt) · [看排查过程](docs/development/)

**Xilinx documented support for Port 1 only in 2022. My custom D8 FPGA design ran both 100GbE ports at line rate for over an hour.**

I connected the two ports on one SN1000 with an OM4 cable. With the host data paths disabled, the FPGA generated and verified **5.5 billion frames each way** at approximately 100 Gb/s per direction, with zero payload or FCS errors. [See the counters](d8/results/endurance_verified.txt) · [Read the engineering diary](docs/development/#english)

**关于官方支持**　[AMD 产品页](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)中的 2×100G QSFP28 描述了板卡接口。仅凭这一项，无法确认 AMD 官方固件支持两口同时跑满 100GbE。上述结果仅适用于这个 D8 实测版本。

**Official support**　The [AMD product page](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) lists 2×100G QSFP28 under board specifications. That entry alone does not establish support for simultaneous line rate on both ports with AMD firmware. These measurements apply to the tested D8 design.

**2026-12-16 · [D8S1 上电诊断 / Power-up diagnostics](d8s1/)**

关机约 30 秒再开机后，D8S1 自动加载，双 Gen3 x8 端点和只读驱动正常。两口均请求低功耗，均未锁定。[D8S2 / P11](d8s2/) 已进入综合。双端点互锁、5 组请求表测试、70 笔 UART 交互仿真和 23 组报文级控制器仿真均通过。88 项管脚与封装检查通过。只读观测工具已通过 7 组协议离线回放，自动初始化仍待上板验证。下方构建命令和一小时长测对应 D8。

D8S1 loaded after a host shutdown with AC connected. Both Gen3 x8 endpoints enumerated. Both cages asserted LPMode and neither receiver locked. [D8S2 / P11](d8s2/) passed the dual-endpoint interlock simulation, five offline request-table test groups, a 70-exchange UART simulation and 23 message-level controller simulations. Vivado synthesis started after all 88 pin and package checks passed. The read-only monitor passed seven offline protocol replay cases. Automatic initialization awaits hardware testing. The build instructions and one-hour result below cover D8.

## 中文

### 为什么做这个项目

翻到 [DS989 第 2 页的表 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)，两个 SN1022 型号都标着 2×100G，同一张表的网络接口一栏却只支持 Port 1。既然两个笼位都接到了 FPGA，自己做一份设计，第二个口能跑到什么程度？

最初调研时，公开资料里很难找到同时列出工程版本、接线、双向持续时间和逐端丢包统计的 SN1000 实测。这个项目想把这些条件和源码一起留下，让别人能在自己的卡上复查结果。

开发从整帧缓存转发开始，先在仿真里检查跨时钟传输、背压和坏帧丢弃。接着在 FPGA 内加入可计数的发包器和校验器，用一根 OM4 光纤连接两个端口。这样在操作系统还没有网卡驱动时，也能分别观察 PCS 锁定、FEC、FCS 和帧内容。

第二个目标是让主机分别使用两个端口。早期 C3 试验采用双 PF，D8 改为两条独立的 PCIe x8 路径，每条路径有自己的 QDMA、队列和端口。最终希望在 Windows 上完成可复现的双口收发测试，并能把光路、FPGA 数据通路和主机驱动的问题分开定位。

这是独立开发项目。部分设计基于 [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) 和 [Taxi](https://github.com/fpganinja/taxi)。这里的 D8 是项目版本名，P9 是源码快照，R4 是实测采用的实现版本。

**[阅读完整开发实录](docs/development/)**　为什么 2,048 帧全对仍要换模块？半小时长测通过后为什么还要改 RTL？从双 PF 走到双 x8，解决了哪些问题？

### 一个插槽，两条链路 · 自研双 Gen4 x8

[AMD 原厂规格](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)列出两种主机连接方式，**Gen3 x16 或单路 Gen4 x8**。两者单向带宽都约为 126 Gb/s。我当时想到，既然一个 Gen4 x8 端点只用八条 lane，能不能用另外八条再做一个端点，让两个光口各走一条 Gen4 x8？

我在 D8 中用两个 PCIe 硬核实现了这个方案。两路都协商到 Gen4 x8 时，扣除线路编码开销的理论单向带宽合计约 252 Gb/s。

实卡最初只看到一个设备。调整 BIOS 的 x8+x8 拆分后，Windows 识别出两个独立端点。两路实际均为 Gen3 x8，主机同向 200G 仍待验证。[看设计图、带宽计算和上机过程 →](docs/pcie/)

### D8 怎么连接

| 逻辑端口 | 挡板标记 | 主机硬核 | 主机接口 | 本地队列 |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |

两路主机数据通路无需 Arm 转发。控制接口运行在 125 MHz，两个 CMAC 分别使用约 322.266 MHz 的时钟。两个端点各自声明最高 Gen4 x8，共用插槽 PERST#，FLR 关闭。主机要同时看到两路，需要支持对应的 x8+x8 拆分。

独立光测时主机链路和数据使能均关闭。光测每帧有 8192 字节 AXI 数据，估算线速时计入以太网开销，按 8216 字节计算。D8 主机路径配置的帧长范围为 64–1518 字节。

### 上板前先看 VCCINT

同一张卡，我先后测到约 0.72 V 和 0.85 V。DS12 黄灯熄灭后连续十次仍读到 0.721 V。**D8 只在 0.85 V 工作点做过实卡验证。** 电压不符或读数不可信时，先暂停加载和压力测试。板管刷写仅为备用方向，尚未执行。

[查看电压时间线、旧工程时序对照、排查步骤和板管回退条件 →](docs/bring-up/)

### 从源码构建 D8

参考环境为 Windows 11、Vivado 2026.2、Python 3.10 或更新版本和 Git。安装支持 xcu26-vsva1365-2L-e 的器件包，并确保 Vivado 可生成 QDMA 5.1、CMAC UltraScale+ 3.1 等所需 IP。只做编译和仿真无需接卡。请在已加载 Vivado 工具环境、能够运行 python 和 vivado.bat 的 PowerShell 中执行。

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

选择新的短路径，使用 ASCII 字符且不要带空格。构建脚本在输出目录下创建 p9，不修改仓库源码。首次准备会从固定版本的上游获取两个未随仓库分发的文件，逐一检查全部 100 个输入的 SHA-256。上游地址、离线方式和许可见 [NOTICE](NOTICE.md)。

| 阶段 | 工作内容 | 主要输出（相对于 D:/d8/p9） |
|---|---|---|
| prepare | 获取依赖、校验输入和光测互锁 | manifest.json |
| project | 创建工程，生成并检查 IP、管脚和时钟 | build/au45n/open_nic_shell/open_nic_shell.xpr |
| synth | 综合 IP 和顶层，检查未解析模块 | synth_final.log、utilization.rpt |
| route | 链接、布局布线、检查时序和 CDC | r4/routed.dcp、r4/timing.rpt、r4/cdc_details.rpt |
| bit | 复核报告、导出并检查镜像和调试探针 | r4/n6_4e364438_lab.bit、同名 .ltx |

想先验证工具环境，可以在另一个新目录分步执行下面两条命令。第二条会从综合开始，继续到 bit。只想跑到指定阶段时，加上对应的 --until 参数。完整构建可能耗时数小时。

~~~powershell
python d8/build.py D:/d8test --until project
python d8/build.py D:/d8test --start synth
~~~

构建会严格核对 P9 快照。若自行修改 RTL，需要更新 [输入清单](d8/p9/manifest.json) 中对应的摘要，并复核受影响的时钟、接口和检查条件。遇到校验失败时先排查版本、换行符和日志。构建脚本不连接硬件，也不写入 Flash。

### 验证结果与边界

- **独立光测，2026-12-15。** 同一张 SN1000 的 QSFP1 和 QSFP2 各装一只 **Finisar FTLC9559REPM**，用一根**康宁（Corning）OM4 12 芯 MPO 跳线**直连。两个方向同时满载至少 3604.983 秒。每方向发送和对端校验均为 5,500,000,000 帧，FCS 错误、FEC 纠正及不可纠正码字均为零。长测前模块已经初始化，固化后另做了启动和短测。
- **主机只读检查，2026-12-16。** 两端均协商为 Gen3 x8。同期光口观测窗口内两路均未取得 PCS 锁定。[P10 / D8S1](d8s1/) 的七笔板管回复均通过校验，两个模块的 LPMode 请求都为高。Gen4 上机、Windows 网络接口、实机 DMA 和虚拟机直通尚未验证。
- **实现边界。** 原 R4 使用 0.85 V 器件模型，WNS +0.023 ns、WHS +0.004 ns。仍有 18 项 Critical CDC 需要复核，另有外部复位、GPIO 和 UART 的 I/O 延迟假设。时序余量较小，其他工具版本和实现结果需单独检查。
- **本次公开版复核。** 从干净检出创建了工程，84 项源码、约束和 IP 引用与原工程一致。用新生成的 CDC 和交叉开关网表通过了双端点仿真。原 R4 的布线、bit 和 LTX 通过公开检查脚本复核。未从公开检出重新完成全程综合、布线和 bit 生成。双口满载一小时的数据来自原 R4。

## English

### Motivation and design goals

In [Table 1 of DS989](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2), both SN1022 SKUs carry a 2×100G label. The network interface entry in that same table limits support to Port 1. With both cages connected to the FPGA, what could a custom design get out of the second port?

The initial survey turned up few SN1000 reports that tied a specific source revision and cabling setup to simultaneous load duration and per-port loss counts. Publishing the code alongside those conditions lets another board owner repeat the experiment.

Can both 100GbE ports on an SN1000 carry sustained traffic before a host driver exists? The first experiments used a store-and-forward datapath to test clock crossings, backpressure and corrupt-frame handling. An FPGA packet generator and checker then made it possible to connect the two ports with an OM4 cable and measure frame integrity, PCS lock, FEC and FCS directly.

The second goal is to expose each port independently to Windows. C3 explored a dual-PF design. D8 gives each port a separate PCIe x8 endpoint, QDMA instance and local queue. The longer-term goal is repeatable host transmit and receive tests that isolate optical, FPGA and driver failures.

D8 identifies the design, P9 the source snapshot and R4 the implementation used on hardware. This independent project builds on Xilinx OpenNIC Shell and Taxi. See [upstream sources and licensing](NOTICE.md).

**[Read the engineering diary](docs/development/#english)** for the lane that needed constant correction despite perfect frame counts, the 32-bit limit that forced an RTL change, and the move from two PFs to two x8 endpoints.

### One slot, two links · Custom dual Gen4 x8 design

[AMD specifies](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) **Gen3 x16 or a single Gen4 x8** for the host connection. Both offer about 126 Gb/s per direction. I wondered if I could use the other eight lanes for a second Gen4 x8 endpoint and give each optical port its own link.

I implemented that idea in D8 using two PCIe blocks. If both negotiate Gen4 x8, their combined theoretical ceiling after line coding is about 252 Gb/s per direction.

Windows initially saw one device. With x8+x8 bifurcation enabled in the BIOS, both endpoints enumerated at Gen3 x8. Sustained 200 Gb/s host RX remains unverified. [See the design and bandwidth calculation →](docs/pcie/#english)

### Architecture

| Endpoint | Front panel | PCIe block | Host datapath | Local queue |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512-bit AXI Stream at 250 MHz | 0 |

Each endpoint advertises up to Gen4 x8. Both share slot PERST# and have FLR disabled. The host must support x8+x8 bifurcation to enumerate both. Control runs at 125 MHz. Each CMAC has its own nominal 322.265625 MHz clock. Neither host path requires Arm software forwarding.

The standalone optical engine runs with the host links and data paths disabled. Each test frame carries 8192 AXI bytes. The wire-rate estimate uses 8216 bytes including Ethernet overhead. The host path is configured for frames of 64–1518 bytes.

### Check VCCINT before hardware testing

I observed both 0.72 V and 0.85 V on this card. Ten readings still showed 0.721 V after the yellow DS12 LED went out. **D8 was tested on hardware at the 0.85 V operating point only.** I pause loading and stress tests if the rail differs or the reading is uncertain. Controller flashing remains an untried contingency.

[See the voltage timeline, earlier timing comparison, triage and recovery plan →](docs/bring-up/#english)

### Build D8

The reference environment uses Windows 11, Vivado 2026.2, Python 3.10+ and Git. Install device support for xcu26-vsva1365-2L-e and ensure the tool can generate the required IP, including QDMA 5.1 and CMAC UltraScale+ 3.1. Use a PowerShell session with Vivado and Python on PATH. No card is required.

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

Use a fresh, short ASCII output path without spaces. The script stages the build under D:/d8/p9. It fetches two files from a pinned upstream revision, verifies all 100 inputs, creates the project and IP, synthesizes the design, runs placement and routing, checks the reports, and writes the lab bitstream and matching probes. A full run can take several hours.

To stop after IP generation and resume later, use the following commands in a separate output directory.

~~~powershell
python d8/build.py D:/d8test --until project
python d8/build.py D:/d8test --start synth
~~~

The ordered stages are prepare, project, synth, route and bit. Use --start and --until to select a range. To supply Vivado explicitly, pass --vivado followed by the path to vivado.bat. See [NOTICE](NOTICE.md) for offline inputs. For custom RTL, update the relevant [source digests](d8/p9/manifest.json) and review any affected interface and timing checks.

The project is under p9/build/au45n/open_nic_shell/. The final files are p9/r4/n6_4e364438_lab.bit and p9/r4/n6_4e364438_lab.ltx. Inspect timing.rpt, cdc_details.rpt and the build logs before considering hardware use. This workflow performs no programming or Flash writes.

### What has been verified

- **Standalone optics, 15 December 2026.** I fitted one **Finisar FTLC9559REPM** transceiver in each port of the same SN1000 and connected QSFP1 directly to QSFP2 with a **Corning OM4 12-fiber MPO patch cable**. Both directions sustained simultaneous load for at least 3604.983 seconds. Each receiver verified 5.5 billion frames with zero FCS errors, corrected FEC codewords or uncorrectable codewords. The modules had already been initialized. Flash boot and a shorter test were checked separately.
- **Read-only host test, 16 December 2026.** Both endpoints negotiated Gen3 x8. Neither optical port achieved PCS lock during the subsequent observation window. [P10 / D8S1](d8s1/) confirmed LPMode high on both cages through seven verified controller replies. Gen4 negotiation, physical host DMA throughput, a Windows network interface and VM passthrough remain unverified.
- **Timing limits.** The original R4 run used the 0.85 V device model, with +0.023 ns setup and +0.004 ns hold slack. Review 18 Critical CDC findings and external reset, GPIO and UART timing assumptions. Recheck timing for every implementation.
- **Public rebuild coverage.** A clean checkout produced the Vivado project with the same 84 source, constraint and IP references. The dual-endpoint simulation passed with freshly generated CDC and crossbar netlists. The public checks also passed on the original routed R4 reports, bitstream and probes. A complete new synthesis-to-bitstream run from this checkout remains unverified. The optical endurance data comes from the original R4 run.

## 开发历程 · Development timeline

| 日期 / Date | 进展 / Milestone |
|---|---|
| 2026-11-15 | [ADK2 双层转接板](hardware/adk2-2l/) · SmartLynq adapter fabrication set, static checks only |
| 2026-12-13 | [整帧转发与光测](optics/) · Store-and-forward, optical test engine and [offline Windows QDMA tests](host/qdma_abi/) |
| 2026-12-14 | [C3 / P5](c3/) · 双 PF 离线实现 / dual-PF implementation, offline only |
| 2026-12-15 | [D8 / P9 R4](d8/) · 双口一小时长测 / standalone endurance, Flash boot and smoke test |
| 2026-12-16 | [双端点上机](d8/results/host-links.txt) · Windows enumeration and read-only diagnostics |
| 2026-12-16 | [D8S1 / P10](d8s1/) · FPGA Flash 回读、自动启动与低功耗请求 / Flash readback, automatic boot and LPMode observations |
| 2026-12-16 | [D8S2 / P11](d8s2/) · 双口初始化源码与离线检查 / Startup sequencer and offline checks |

## 复现实验 · Reproduce the tests

From the repository root, replay the archived counters with Python alone. 在仓库根目录执行，复核 725 组采样、每方向帧数、错误计数和估算线速。回放使用标称 MAC 频率，估算值为 100.000000 Gb/s，原记录为 99.999992 Gb/s。 The nominal-clock replay and the archived estimate agree to three decimal places.

~~~powershell
python d8/results/verify.py
~~~

After synthesis, run the dual-endpoint XSim test using the generated IP netlists. 综合后可运行双端点仿真，覆盖启停、单端重启和 405 次模拟 BAR2 读取。QDMA 硬核由接口模型替代。The QDMA hard IP is modeled at its interface.

~~~powershell
python d8/sim/test.py D:/d8
~~~

| 资料 / Resource | 内容 / Scope |
|---|---|
| [D8 details](d8/) · [RTL](d8/p9/src/) · [Constraints](d8/p9/constr/au45n/) | 双端点架构与板级约束 / endpoint design and build constraints |
| [Project](d8/results/project.txt) · [XSim](d8/results/simulation.txt) · [R4](d8/results/implementation.txt) | 工程检查、仿真与原实现 / preflight, simulation and original implementation |
| [Counters](d8/results/counters.txt) · [Endurance](d8/results/endurance_verified.txt) · [Smoke](d8/results/smoke_verified.txt) | 筛选后的计数记录与复核结果 / filtered counters and verified totals |
| [PCIe](d8/results/host-links.txt) · [PCS/FEC](d8/results/host-optics.txt) | 主机协商与冷启动观测 / host negotiation and cold-start observations |
| [ADK2](hardware/adk2-2l/) · [Optics](optics/) · [C3](c3/) · [QDMA](host/qdma_abi/) | 双层转接板、早期转发、双 PF 和离线环测试 / adapter, forwarding, dual PF and offline ring tests |

## 四路 GTY 眼图与四路 GTM 采样 · GTY eyes and GTM samples

2026-12-14 · EYE2 · OM4 · 25.78125 Gb/s NRZ per lane

上半图为 QSFP1 的四路 GTY 二维 BER 眼图，每路扫描 33 × 127 个点。下半图为 QSFP2 的四路 GTM 均衡后电平及分布，每路 1,750 个 ADC 样本。GTM 横轴是样本序号，不能据此读取眼宽或误码率。采集时外部链路已建立，发包器空闲。

The upper panels show four GTY receiver eye scans on QSFP1. The lower panels show four GTM post-equalization sample traces and histograms on QSFP2. GTM samples are indexed by sample number and cannot establish eye width or BER. The links were up with the generator idle, separate from the D8 endurance run.

[![EYE2 · Four GTY BER eye scans and four GTM amplitude distributions](docs/development/eye2/receivers.png)](docs/development/eye2/receivers.png)

## 实测截图 · Archived test dashboards

2026-12-15，独立底板，OM4 双口直连。下图来自测试时保存的页面。Screenshots rendered from the saved test dashboards. The progress page predates the Windows host test.

![D8 OM4 optical counters showing 5.5 billion frames per direction](d8/results/endurance.png)

<details>
<summary>实卡进度与此前眼图试验 · Bring-up milestones and earlier transceiver tests</summary>

![D8 progress after the Flash boot check](d8/results/progress.png)

</details>

## 许可 · Licensing

请按文件保留各自的版权与许可标记。See [NOTICE](NOTICE.md) for upstream revisions, modifications and per-file licensing. The two-layer adapter is distributed separately from the RTL. Only the fabrication files for that revision are included.
