# Alveo SN1000 双口 100GbE 自研 FPGA 固件

[English](README_EN.md) · [编译 D8](#编译-d8) · [板级排障与 VCCINT 踩坑](docs/bring-up/) · [GTY 眼图与 GTM 采样](docs/development/eye2/receivers.png) · [开发日志](docs/development/) · [顶层 RTL](d8/p9/src/open_nic_shell.sv) · [烤机计数](d8/results/endurance_verified.txt)

Xilinx 在 2022 年的 [DS989 v1.4](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) 里给 SN1000 标了两个 100G 光口，官方的 100GbE 配置却只能用 Port 1。我给这张卡重写了 FPGA 数据通路，**两个口同时跑满 100G，连续烤机一小时，双向共发送 110 亿帧，逐帧校验零错误。**

这张卡上两个光口接的收发器还不一样。**QSFP1 接 4 路 GTY，QSFP2 接 4 路 GTM**，每路跑 25.78125 Gb/s NRZ。我在 XCU26 里给每个口各接了一个 CMAC 和一个独立的 PCIe x8 端点，数据不用经过板载 Arm 转发。

个人独立开发，GPT-6.3 Astra 辅助。工程用到了 [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) 和 [Taxi](https://github.com/fpganinja/taxi)。

## 双口 100G 烤机

当时 Windows 网卡驱动还没写好，干脆把发包器和校验器都放进 FPGA。两个口各插一只 Finisar `FTLC9559REPM`（100GBASE-SR4），用一根康宁 OM4 12 芯 MPO 跳线直连。两边同时发包，收到对面的帧就逐帧校验。测试时光模块已经初始化，主机 DMA 关闭。

| 2026-12-15 · D8 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| 线上速率 | 99.999992 Gb/s | 99.999992 Gb/s |
| 发送帧数 | 5,500,000,000 | 5,500,000,000 |
| 对端校验通过 | 5,500,000,000 | 5,500,000,000 |
| 内容错误 / FCS 错误 | 0 / 0 | 0 / 0 |
| FEC 已纠正 / 不可纠正码字 | 0 / 0 | 0 / 0 |

两路同时满载至少 **3,604.983 秒**。每帧 AXI 数据 8,192 字节，算上以太网开销按 8,216 字节估算线速。[查看计数记录](d8/results/endurance_verified.txt) · [烤机截图](d8/results/endurance.png)

## 一个插槽，PCIe 3.0 x16 → 4.0 x8 × 2

[原厂给的两种接法](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)是 Gen3 x16 和单路 Gen4 x8，扣掉线路编码开销，单向都只有约 126 Gb/s。两个口一起往主机送数据，需要 200 Gb/s。

我当时想，Gen4 x8 只占了半个插槽，剩下八条 lane 正好留给另一个口。于是把 XCU26 上的两个 PCIe 硬核都用上了，每个光口各走一路 QDMA。两路都协商到 Gen4 x8 的话，单向合计约 252 Gb/s，还没扣 PCIe 事务开销。[接线图和带宽计算](docs/pcie/)

第一次上机，Windows 只认出一个设备。进 BIOS 把插槽拆成 `x8+x8` 后，[两个端点都出来了](d8/results/host-links.txt)。这台机器只能跑到双 Gen3 x8，**双 Gen4 x8 协商和主机 200G DMA 吞吐还没测**。

## 关机再开机，两个光口都没锁

12 月 16 日，整机关机约 30 秒再开机，期间没拔市电。FPGA 从 Flash 自动加载，Windows 能读到两个端点的 BAR 寄存器。[D8S1 读回的板管状态](d8s1/)显示两个模块都在位，复位已释放，但两个 `LPMode` 引脚都是高电平。接下来 30 秒里，两路 RX PCS 都没锁定，FEC 也没对齐。

[D8S2](d8s2/) 加了上电初始化，启动时逐个检查模块、拉低 `LPMode`，再读回确认。串口仿真已经跑通，Vivado 还在做顶层综合。等上板再看两路 PCS 能不能锁住。

## 上板前先量 VCCINT

同一张卡，我测到过 `0.72 V` 和 `0.85 V`。有一次 DS12 黄灯都灭了，连读十次还是 `0.721 V`。**别光看灯，加载 D8 和打流前先确认 VCCINT 稳在 0.85 V。**

烤机用的 R4 按 0.85 V 模型跑时序，WNS 只剩 +0.023 ns，WHS 只剩 +0.004 ns。还有 18 项 Critical CDC 要复核，外部复位、GPIO 和 UART 的时序假设也要核对。刷板管的办法写在[排障记录](docs/bring-up/)里，我还没刷过。

## D8 端口对应关系

| 逻辑端口 | 挡板标记 | 主机硬核 | 主机接口 | 本地队列 |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |

控制接口跑 125 MHz，两个 CMAC 各用一路 322.265625 MHz 时钟。两个端点共用插槽的 PERST#，都关闭了 FLR。主机收发通路的帧长设为 64–1518 字节。

## 编译 D8

参考环境为 Windows 11、Vivado 2026.2、Python 3.10 或更新版本和 Git。安装支持 xcu26-vsva1365-2L-e 的器件包，并确保 Vivado 可生成 QDMA 5.1、CMAC UltraScale+ 3.1 等所需 IP。只做编译和仿真无需接卡。请在已加载 Vivado 工具环境、能够运行 python 和 vivado.bat 的 PowerShell 中执行。

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

选择新的短路径，使用 ASCII 字符且不要带空格。构建脚本在输出目录下创建 p9，不修改仓库源码。首次准备会从固定版本的上游获取两个未随仓库分发的文件，检查输入文件的 SHA-256。上游地址、离线方式和许可见 [NOTICE](NOTICE.md)。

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

我重新克隆了公开仓库，用这份代码建好 Vivado 工程，跑通了双端点仿真。完整的综合、布局布线和 bit 生成还没从头重跑。上面的一小时烤机用的是原工程的 R4 版本。

## 复核烤机数据和仿真

在仓库根目录执行下面的命令，只需要 Python。脚本从[采样记录](d8/results/counters.txt)重新计算帧数、错误计数和线速。按标称 MAC 时钟算出来是 100.000000 Gb/s，原记录是 99.999992 Gb/s。

~~~powershell
python d8/results/verify.py
~~~

综合完成后，用生成的 IP 网表跑 XSim，检查两个端点的启停、单端重启和 BAR2 读取。仿真里用接口模型代替 QDMA 硬核。

~~~powershell
python d8/sim/test.py D:/d8
~~~

## 开发记录

| 日期 | 进展 |
|---|---|
| 2026-11-15 | [双层 ADK2 转接板](hardware/adk2-2l/)，只做过静态检查 |
| 2026-12-13 | [整帧缓存转发和光口测试](optics/)，[Windows QDMA 离线测试](host/qdma_abi/) |
| 2026-12-14 | [C3 双 PF](c3/) 完成离线实现，未上板 |
| 2026-12-15 | [D8 双端点](d8/) 双口满载一小时，另测了 Flash 启动和[短时收发](d8/results/smoke_verified.txt) |
| 2026-12-16 | Windows 识别双端点，[D8S1](d8s1/) 读回板管状态，[D8S2](d8s2/) 加入光模块初始化 |

D8 的源码快照是 P9，实测版本是 R4。[源码](d8/p9/src/) · [约束](d8/p9/constr/au45n/) · [工程检查](d8/results/project.txt) · [仿真](d8/results/simulation.txt) · [布局布线和时序](d8/results/implementation.txt) · [上电后光口状态](d8/results/host-optics.txt)

## GTY 眼图与 GTM 采样

2026-12-14，OM4 直连，每路 25.78125 Gb/s NRZ。

上半图为 QSFP1 的四路 GTY 二维 BER 眼图，每路扫描 33 × 127 个点。下半图为 QSFP2 的四路 GTM 均衡后电平及分布，每路 1,750 个 ADC 样本。GTM 横轴是样本序号，不能据此读取眼宽或误码率。采集时外部链路已建立，发包器空闲。

[![四路 GTY 眼图和四路 GTM 电平分布](docs/development/eye2/receivers.png)](docs/development/eye2/receivers.png)

## 烤机截图

2026-12-15，独立底板，OM4 双口直连。这两张截图来自当时保存的测试页面，那时还没上 Windows 测双端点。

![双口各收发 55 亿帧](d8/results/endurance.png)

<details>
<summary>Flash 启动和早期收发器测试</summary>

![上板进度](d8/results/progress.png)

</details>

## 许可

请保留各文件的版权和许可标记。上游版本、修改内容和许可见 [NOTICE](NOTICE.md)。双层转接板单独提供加工文件。
