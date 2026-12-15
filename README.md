# Alveo SN1000 双口 100GbE 自研 FPGA 固件

## [English README · Alveo SN1000 FPGA Firmware — Dual 100GbE + Dual PCIe x8 →](README_EN.md)

[编译](#编译-d8) · [板级排障与 VCCINT 踩坑](docs/bring-up/) · [GTY 眼图与 GTM 采样](docs/development/eye2/receivers.png) · [开发日志](docs/development/) · [顶层 RTL](d8/p9/src/open_nic_shell.sv) · [烤机计数](d8/results/endurance_verified.txt)

Xilinx 2022 年的 [DS989 v1.4](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) 把 SN1000 的硬件规格写成了 2×100G QSFP28，同一张表里，100GbE 却只支持 Port 1。换上自己写的 FPGA 固件，**两个光口同时跑满 100G，连续一小时，110 亿帧全部校验通过。**

[![SN1000 双口 100G 架构图，主机双 Gen4 x8，当前实测双 Gen3 x8，板载 Arm 预留 x8](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

- **双口 100G，GTY 和 GTM 各跑一路。** 这张卡用的是 `xcu26-vsva1365-2L-e`。QSFP1 接 4 路 GTY，QSFP2 接 4 路 GTM，每路 25.78125 Gb/s NRZ。两个口各用一个 322.265625 MHz 的 CMAC，全双工收发，当前收发通路由 FPGA 直接处理。
- **单槽双端点，PCIe 3.0 x16 → 4.0 x8 × 2。** [原厂支持 Gen3 x16 或单路 Gen4 x8](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)，扣掉线路编码开销，单向都只有约 126 Gb/s，喂不饱两个 100G 口。我把 `X0Y0` 和 `X0Y1` 两个 PCIe 硬核都用上了，BIOS 里把插槽拆成 `x8+x8`。每个口独占一路 x8 和一个 QDMA，AXI-Stream 位宽 512 位，时钟 250 MHz。两路都协商到 Gen4 x8 时，理论单向合计约 252 Gb/s。[拆分方案与带宽计算](docs/pcie/)
- **同卡双口光纤直连。** 两只 Finisar `FTLC9559REPM`（100GBASE-SR4），一根康宁 OM4 MPO-12 跳线。FPGA 双向同时满载至少 **3,604.983 秒**，每个方向 55 亿帧，计入以太网开销每帧 8,216 字节。FCS 错误、FEC 已纠正和不可纠正码字计数全为零。

**主机实测到双 Gen3 x8。** 这台机器上，Windows 起初只认出一个设备，打开插槽拆分后才[认出两个独立端点](d8/results/host-links.txt)。双 Gen4 x8 和主机侧 200G DMA 吞吐还没测。

**板载 Arm 留到下一阶段。** FPGA 和 Arm 之间单独预留了一条 PCIe x8，和主机插槽拆出的两路 x8 相互独立。Arm 侧还没开始开发，等双 QSFP28 和 Windows 驱动做完再接着做。

个人独立开发，GPT-6.3 Astra 辅助。工程用到了 [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) 和 [Taxi](https://github.com/fpganinja/taxi)。

## 双口烤机实测

当时 Windows 网卡驱动还没写好，我把发包器和校验器都放进了 FPGA。两边同时发包，各自逐帧检查对面送来的数据。烤机前两只光模块已经初始化，测试期间关闭主机 DMA。

| 2026-12-15 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| 线上速率 | 99.999992 Gb/s | 99.999992 Gb/s |
| 发送帧数 | 5,500,000,000 | 5,500,000,000 |
| 对端校验通过 | 5,500,000,000 | 5,500,000,000 |
| 内容错误 / FCS 错误 | 0 / 0 | 0 / 0 |
| FEC 已纠正 / 不可纠正码字 | 0 / 0 | 0 / 0 |

每帧 AXI 数据 8,192 字节，线速按 8,216 字节折算。[完整计数](d8/results/endurance_verified.txt) · [烤机截图](d8/results/endurance.png)

## 上电排障

**先量 VCCINT。** 同一张卡测到过 `0.72 V` 和 `0.85 V`。有一次 DS12 黄灯都灭了，连读十次还是 `0.721 V`。**加载固件和打流前，先确认 VCCINT 稳在 0.85 V。**

烤机用的版本按 0.85 V 模型收敛，WNS 只剩 +0.023 ns，WHS 只剩 +0.004 ns。还有 18 项 Critical CDC 待复核。换版本重新跑实现时，也要核对外部复位、GPIO 和 UART 的时序约束。暂不修改板管固件。[电压记录和排查过程](docs/bring-up/)

**关机再开机，两个光口都没锁。** 整机关机约 30 秒再开机，期间没拔市电。FPGA 从 Flash 自动加载，主机侧通过 PCIe BAR 只读轮询两个端点的状态。从板管读到的状态看，两个 QSFP28 模块都在位，复位已释放，两个笼位的 `LPMode` 引脚却都被拉高了。观察 30 秒，两路 RX PCS 都没锁定，FEC 也没对齐。[上电实测](d8s1/)

新版固件在启动时逐个检查模块，拉低 `LPMode` 后再读回确认。串口仿真和顶层综合已通过，正在布局布线。上板后要对比拉低前后的 PCS 和 FEC 状态，确认失锁是否和低功耗模式有关。[初始化进度](d8s2/)

## 端口对应关系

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

若自行修改 RTL，需要更新 [输入清单](d8/p9/manifest.json) 中对应的摘要，并复核受影响的时钟、接口和检查条件。遇到校验失败时先排查版本、换行符和日志。构建脚本不连接硬件，也不写入 Flash。

用刚克隆的公开源码重建了 Vivado 工程，双端点仿真通过。公开版还没从头跑完综合、布局布线和 bit 生成。一小时烤机用的是原工程。

## 复核烤机数据和仿真

在仓库根目录执行下面的命令，只需要 Python。脚本从[采样记录](d8/results/counters.txt)重新计算帧数、错误计数和线速。按标称 MAC 时钟算出来是 100.000000 Gb/s，原记录是 99.999992 Gb/s。

~~~powershell
python d8/results/verify.py
~~~

综合完成后，用生成的 IP 网表跑 XSim，检查两个端点的启停、单端重启和 BAR2 读取。仿真里用接口模型代替 QDMA 硬核。

~~~powershell
python d8/sim/test.py D:/d8
~~~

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

## 开发记录

| 日期 | 进展 |
|---|---|
| 2026-11-15 | [双层 ADK2 转接板](hardware/adk2-2l/) · [制板包](hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip) · [物料表](hardware/adk2-2l/BOM.csv)，仅做过静态检查 |
| 2026-12-13 | [整帧缓存转发和光口测试](optics/)，[Windows QDMA 离线测试](host/qdma_abi/) |
| 2026-12-14 | [C3 双 PF](c3/) 完成离线实现，未上板 |
| 2026-12-15 | [D8 双端点](d8/) 双口满载一小时，另测了 Flash 启动和[短时收发](d8/results/smoke_verified.txt) |
| 2026-12-16 | Windows 识别双端点，[D8S1](d8s1/) 读回板管状态，[D8S2](d8s2/) 加入光模块初始化 |

D8 的源码快照是 P9，烤机用的是 R4。D8S1（P10）用于上电诊断，D8S2（P11）加入自动初始化。

[源码](d8/p9/src/) · [约束](d8/p9/constr/au45n/) · [工程检查](d8/results/project.txt) · [仿真](d8/results/simulation.txt) · [布局布线和时序](d8/results/implementation.txt) · [上电后光口状态](d8/results/host-optics.txt)

## 许可

请保留各文件的版权和许可标记。上游版本、修改内容和许可见 [NOTICE](NOTICE.md)。双层转接板单独提供加工文件。
