# Alveo SN1000 双 100GbE + 双 PCIe Gen4 x8 SmartNIC

## [English →](README_EN.md) · Alveo&nbsp;SN1000 Dual&nbsp;100GbE + Dual&nbsp;PCIe&nbsp;Gen4&nbsp;x8&nbsp;SmartNIC

[编译](#编译-d8) · [引脚与通道](docs/board/) · [板级排障与 VCCINT 踩坑](docs/bring-up/) · [GTY 眼图与 GTM 采样](docs/development/eye2/receivers.png) · [开发日志](docs/development/) · [顶层 RTL](d8/p9/src/open_nic_shell.sv) · [烤机计数](d8/results/endurance_verified.txt)

起初就是想在 Windows 下把这张 Alveo SN1000 当双口 100G 网卡用。翻开 Xilinx 2022 年的 [DS989 v1.4](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)，板卡规格写着 2×100G QSFP28，100GbE 配置却只列了 Port 1。

驱动还没写完，先把卡插在独立底板上测光路。关掉主机 DMA，拿一根 OM4 跳线把两个口直连，发包和逐帧校验都放进 FPGA。**两个光口同时跑满 100G 超过一小时。每个方向发 55 亿帧，合计 110 亿帧全部校验通过，FCS 错误、FEC 已纠正和不可纠正码字增量均为零。**

**主机侧把一个 x16 插槽拆成两路独立的 PCIe Gen4 x8。** 每个 100G 口独占八条通道和一套 QDMA。测试机在 BIOS 里打开 `x8+x8` 拆分后，两路实际都协商到 Gen3 x8。双 Gen4 x8 和主机侧 200G DMA 吞吐还没实测。

[![SN1000 双口 100G 架构图，主机双 Gen4 x8，当前实测双 Gen3 x8，板载 Arm 预留 x8](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

把卡换回主机，Windows 认出了两个 PCIe 端点，两个光口却都没锁。查下来差在上电这一步。底板长测前两只模块已经初始化过，重新上电后，两个笼位的 `LPMode` 引脚都是高电平。[板管排查记录](#同一份位流换回主机就没锁)

> **上板先量 VCCINT。** 同一张卡上读到过 0.72 V 和 0.85 V。D8 只在 0.85 V 下做过时序分析和实测。电压没确认稳在 0.85 V 之前，先别加载 D8 位流或打流。[板级排障记录](docs/bring-up/)

## 两个光口，两种收发器

这张卡用的是 `xcu26-vsva1365-2L-e`。QSFP1 接 4 路 GTY，QSFP2 接 4 路 GTM。[Taxi](https://github.com/fpganinja/taxi) 的 AU45N 示例只开了 QSFP1。第二个口从收发器原语到复位、校准流程都不一样，没法直接照抄。设计参考 [OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) 的双 CMAC 结构，两边的时钟和复位分开处理。每条 lane 跑 25.78125 Gb/s NRZ，两个 CMAC 各用一路 322.265625 MHz 时钟。

12 月 15 日在独立底板上跑双口外部环回，两个笼位各插一只已初始化的 Finisar `FTLC9559REPM`（100GBASE-SR4），中间用一根康宁 OM4 MPO-12 跳线对接，主机 DMA 全程关闭。

| 2026-12-15 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| 线上速率 | 99.999992 Gb/s | 99.999992 Gb/s |
| 发送帧数 | 5,500,000,000 | 5,500,000,000 |
| 对端校验通过 | 5,500,000,000 | 5,500,000,000 |
| 内容错误 / FCS 错误 | 0 / 0 | 0 / 0 |
| FEC 已纠正 / 不可纠正码字 | 0 / 0 | 0 / 0 |

每帧在 AXI-Stream 上带 8,192 字节数据，加上前导码、FCS 和帧间隔，按 8,216 字节算线速。两边各发了 3,615.040 秒。把[采样记录](d8/results/endurance_verified.txt)按时间戳对齐，能确认同时满载的部分至少有 **3,604.983 秒**。

前一版跑满半小时后，想延长到一小时，光改 Tcl 里的等待时间没用。发包器发够预设帧数就会停。按这个帧长，100G 跑一小时要发近 55 亿帧，32 位计数器装不下。于是把[发包器](d8/p9/src/sn1000_optical_test.sv)的主计数器和写进首拍的帧序号都扩到了 33 位，免得跨过 2³² 帧后对端收到重复序号。

![双口各收发 55 亿帧](d8/results/endurance.png)

## 一个插槽，两路 Gen4 x8

[原厂列出的主机配置](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)是 Gen3 x16 和单路 Gen4 x8。扣掉128b/130b 编码开销，单向都只有约 126 Gb/s。两个 100G 口同时往主机送数据，单向就要接近 200 Gb/s。

我当时看中的是 Gen4 x8 只占半个 x16 插槽，剩下八条 lane 正好给第二个口。D8 把 `X0Y0` 和 `X0Y1` 两个 PCIe 硬核都用上，每个光口各接一套 QDMA。如果两路都协商到 Gen4 x8，扣掉编码开销，单向理论带宽合计约 252 Gb/s。[拆分方案与带宽计算](docs/pcie/)

第一次装机启动，Windows 只认出一个设备。进 BIOS 把对应插槽拆成 `x8+x8`，重启后[两个端点都认出来了](d8/results/host-links.txt)。接光纤时看清挡板标记，逻辑口 `PORT 0` 对应的是 `QSFP2`。

| 逻辑端口 | 挡板标记 | 主机硬核 | 主机接口 | 本地队列 |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |

两个端点共用插槽的 `PERST#`，都关了 FLR。控制接口跑 125 MHz。主机收发通路的帧长设为 64–1518 字节，和光口烤机用的长帧不同。

FPGA 和板载 Arm 之间还单独留了一条板内 PCIe x8，不占主机插槽的 16 条通道。[D9 的双 PF](docs/pcie/#d9-pf)在这条板内链路上，两个主机端点各自只开 PF0。SW9 的板内 QDMA IP 最高配置为 Gen4 x8，按 Gen3 x8 估算板内带宽，实际协商结果还没测。

## 同一份位流，换回主机就没锁

底板长测那天，切换 FPGA 位流时板卡一直带电，两只光模块已经收到过退出低功耗模式的命令。换回主机后，两路 MAC 时钟都在跑，[连盯了 30 秒](d8/results/host-optics.txt)，RX PCS 一直没锁，FEC 也没对齐。

为了看清上电后的状态，D8S1 在 FPGA 里加了个只读窗口查板管。整机关机约 30 秒再开，没拔市电。FPGA 从 Flash 自动加载，主机能轮询两个端点的 BAR。[板管读回的状态](d8s1/)里，两只模块都在位，复位也释放了，偏偏两个笼位的 `LPMode` 都是高电平。

[D8S2](d8s2/) 启动时逐个核对模块、拉低 `LPMode`，再读回引脚状态。第一次读两只模块的 ID 时，板管都回了 `0x05`，各重读一次就过了。两边的 GPIO 都从 `0x9C` 变成了 `0x99`。

同一份 D8S2，单独重载 FPGA 和整机断电再开，跑出了两种结果。

- **主机开着，只让 FPGA 从 Flash 重载**。分两次看空闲链路，一次 60 秒，一次 300 秒。两个口都保持锁定，FEC 纠错和符号错误计数都没动。
- **整机断电再开**。两路 PCIe 都协商到 Gen3 x8，光口也都锁住了，但 QSFP1 → QSFP2 一直在纠错，错误符号集中在 QSFP2 接收 CH1。反向没出错，两边都没新增不可纠正码字。

这几轮只看空闲链路，没发测试帧。同一次冷启动后没动过接线，也没复位，分四次各看了约一分钟，经 FEC 纠正的码字占比从 **48.84%** 降到 **44.80%、31.61%、22.06%**。每秒都有新增。这几个数是码字占比，不能拿来当 BER。[计数器增量和启动时序对照](d8s2/)

放着不动，纠错比例也会往下掉。单看复位后的数字，很难判断重训有没有用。于是 [D8S3](d8s3/) 在同一次启动里给 QSFP2 的四路 GTM RX 发一次复位请求，复位前和重新锁定并稳定后各测 60 秒。[重开布线检查点复测](docs/development/#d8s3)，建立余量还是 19 ps，保持余量只有 1 ps。

写完 Flash 重新开机，D8S3 从 Flash 自动加载，两路 PCIe 都协商到了 Gen3 x8。**重训前那一分钟，QSFP2 就已经没有纠错了。** 重训后的一分钟、随后双口单独观察的五分钟也都没出错。这次没复现 CH1 的问题。[这次只看了空闲链路](docs/development/#d8s3-restart)，没打流，也没确认交流电源是否断开。

### DS12 灭了也得量电压

有一次等到 DS12 黄灯熄灭，又连读了十次 VCCINT，十次都是 `0.721 V`。跑一小时长测的 D8 R4 按 0.85 V 模型跑时序，WNS 只剩 +0.023 ns，WHS 只剩 +0.004 ns。还有 18 项 Critical CDC 待复核。重新跑实现时也要核对外部复位、GPIO 和 UART 约束。板管固件一直没刷过。[电压记录和排查过程](docs/bring-up/)

[上板读重训前后的计数](d8s3/#readback) · [Windows 双路 BAR2 读回与 BAR0 读写](docs/development/#bar2-s3)

## 编译 D8

下面编译的是基准版 D8。要跑 QSFP2 接收端重启实验，直接用 [D8S3 构建脚本](d8s3/#编译-d8s3)。

[D8S4 队列排空实验](d8s4/) 包含双端点 RTL、XSim 仿真和位流构建脚本。实验工程已完成布线和时序复核，实卡从 Flash 自动启动。KMDF 0.9.4 先用 CPU 做了[缓冲区对拷](docs/development/#d8s4-kmdf)。换到 0.9.5 后，[硬件 DMA 双向各传了一帧](docs/development/#d8s4-first-dma)，64 字节全部匹配。当时 PORT0 在 ACK 前检查未通过。

[KMDF 0.9.6.8](docs/development/#d8s4-wrap-board) 在双 Gen3 x8 上双向各传 256 帧，每帧 64 字节。512 帧校验通过，两端 CQ ACK 都到 256，STOP 均通过。描述符索引回绕、credit 归零后，RX W1 仍为 `0x300`。排空未确认，两端 DMA 缓冲区都保留了。持续吞吐待测。

[KMDF 0.9.6.9](docs/development/#d8s4-clear-board) 把接收队列软件上下文的 `INV` 换成 `CLEAR` 后，两端 RX W1 都回到了 0。驱动释放缓冲区，原地重建队列再跑一轮。每轮每端收发各 256 帧，每帧 64 字节。两轮双向共 1,024 帧全部校验通过，持续吞吐和 NDIS 联网还没测。

**D9 开发中** · [帧交换原型源码与离线构建](d9/)默认保留双路主机直通。SW9 重新打开布线检查点后确认 WNS +0.013 ns、WHS +0.010 ns。仍有 3 条严重警告、20 个 Critical CDC 目标和时钟及 I/O 约束待复核。尚未签核或上板。[开发记录](docs/development/#d9-switch)

一小时双口长测跑的是原工程编出的 R4 位流。用全新克隆的公开版 D8 源码建过 Vivado 工程，双端点仿真也跑通了。从综合、布局布线到生成 bit，还没用公开版从头跑一遍。

参考环境为 Windows 11、Vivado 2026.2、Python 3.10+ 和 Git。安装支持 `xcu26-vsva1365-2L-e` 的器件包，并确保 Vivado 可生成 QDMA 5.1、CMAC UltraScale+ 3.1 等所需 IP。只做编译和仿真无需接卡。请在已加载 Vivado 工具环境、能够运行 `python` 和 `vivado.bat` 的 PowerShell 中执行。

~~~powershell
git clone https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA.git sn1000
cd sn1000
python d8/build.py D:/d8
~~~

选择新的短路径，使用 ASCII 字符且不要带空格。构建脚本在输出目录下创建 `p9`，不修改仓库源码。首次准备会从固定版本的上游获取两个未随仓库分发的文件，检查输入文件的 SHA-256。上游地址、离线准备方式和许可见 [NOTICE](NOTICE.md)。

| 阶段 | 工作内容 | 主要输出（相对于 D:/d8/p9） |
|---|---|---|
| prepare | 获取依赖、校验输入和光测互锁 | manifest.json |
| project | 创建工程，生成并检查 IP、管脚和时钟 | build/au45n/open_nic_shell/open_nic_shell.xpr |
| synth | 综合 IP 和顶层，检查未解析模块 | synth_final.log、utilization.rpt |
| route | 链接、布局布线、检查时序和 CDC | r4/routed.dcp、r4/timing.rpt、r4/cdc_details.rpt |
| bit | 复核报告、导出并检查镜像和调试探针 | r4/n6_4e364438_lab.bit、同名 .ltx |

想先验证工具环境，可以在另一个新目录分步执行下面两条命令。第一条建完工程和 IP 就停，第二条从综合接着跑到生成 bit。只想跑到指定阶段时，加上对应的 `--until` 参数。完整构建可能耗时数小时。

~~~powershell
python d8/build.py D:/d8test --until project
python d8/build.py D:/d8test --start synth
~~~

改了 RTL 后，记得同步更新 [输入清单](d8/p9/manifest.json) 中对应的摘要，并复核受影响的时钟、接口和检查条件。遇到校验失败时先排查版本、换行符和日志。构建脚本不连接硬件，也不写入 Flash。

## 复核烤机数据和仿真

在仓库根目录执行下面的命令，只需要 Python。脚本从[采样记录](d8/results/counters.txt)重新计算帧数、错误计数和线速。按标称 MAC 时钟算出来是 100.000000 Gb/s，[烤机报告](d8/results/endurance_verified.txt)记的是 99.999992 Gb/s。

~~~powershell
python d8/results/verify.py
~~~

综合完成后，用生成的 IP 网表跑双端点 XSim 仿真，检查两个端点的启停、单端重启和 BAR2 读取。仿真里用接口模型代替 QDMA 硬核。

~~~powershell
python d8/sim/test.py D:/d8
~~~

## GTY 眼图与 GTM 采样

2026-12-14 采集，同卡双口用 OM4 跳线直连，每条通道跑 25.78125 Gb/s NRZ。

上半图为 QSFP1 的四路 GTY 二维 BER 眼图，每路扫描 33 × 127 个点。下半图为 QSFP2 的四路 GTM 均衡后电平及分布，每路 1,750 个 ADC 样本。GTM 横轴只是样本序号，不能据此读取眼宽或误码率。采集时外部链路已建立，发包器空闲。

[![四路 GTY 眼图和四路 GTM 电平分布](docs/development/eye2/receivers.png)](docs/development/eye2/receivers.png)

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

D8 对应源码快照 P9，一小时长测上板跑的是 R4。后续 D8S1（P10）查上电状态，D8S2（P11）加光模块自动初始化，D8S3（P12）做 QSFP2 接收端重训前后对照，D8S4（P13）做双端点 C2H 队列排空。

[源码](d8/p9/src/) · [约束](d8/p9/constr/au45n/) · [工程检查](d8/results/project.txt) · [仿真](d8/results/simulation.txt) · [布局布线和时序](d8/results/implementation.txt) · [上电后光口状态](d8/results/host-optics.txt)

## 许可

个人独立开发，GPT-6.3 Astra 辅助。

请保留各文件的版权和许可标记。上游版本、修改内容和许可见 [NOTICE](NOTICE.md)。双层转接板单独提供加工文件。
