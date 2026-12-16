# Alveo SN1000 双 100GbE + 双 PCIe Gen4 x8 SmartNIC

## [English →](README_EN.md) · Alveo&nbsp;SN1000 Dual&nbsp;100GbE + Dual&nbsp;PCIe&nbsp;Gen4&nbsp;x8&nbsp;SmartNIC

[编译](#编译-d8) · [板级排障与 VCCINT 踩坑](docs/bring-up/) · [GTY 眼图与 GTM 采样](docs/development/eye2/receivers.png) · [开发日志](docs/development/) · [顶层 RTL](d8/p9/src/open_nic_shell.sv) · [烤机计数](d8/results/endurance_verified.txt)

最初想在 Windows 下把 SN1000 当双口 100G 网卡用。翻开 Xilinx 2022 年的 [DS989 v1.4](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)，同一张表里，硬件一栏写着 2×100G QSFP28，100GbE 配置却只列了 Port 1。

驱动还没写好，先试试这张卡本身能跑多快。把卡插在独立底板上，一根 OM4 跳线直连两个口，收发和逐帧校验都放在 FPGA 里做，关掉主机 DMA。**两个口同时跑满 100G 超过一小时。每边发了 55 亿帧，合计 110 亿帧全部校验通过，FCS 错误、FEC 纠正和不可纠正码字都是零。**

**一个 x16 插槽，拆成两路独立的 PCIe Gen4 x8。** 每个 100G 口独占一套 QDMA 和八条 PCIe 通道。测试机在 BIOS 里开启 `x8+x8` 拆分后，两路实际都协商到 Gen3 x8。双 Gen4 x8 和主机侧 200G DMA 吞吐还没测。

[![SN1000 双口 100G 架构图，主机双 Gen4 x8，当前实测双 Gen3 x8，板载 Arm 预留 x8](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

换回主机，Windows 认出了两个 PCIe 端点，两个光口却都没锁。差别出在开机这一步。烤机前光模块已经初始化过，重新上电后，两只模块的 `LPMode` 都是高电平。[板管排查记录](#同一份位流换回主机就没锁)

> **上板先量 VCCINT。** 同一张卡上读到过 0.72 V 和 0.85 V。D8 只在 0.85 V 下做过时序分析和实测。电压没确认稳在 0.85 V 之前，先别加载 D8 位流或打流。[板级排障记录](docs/bring-up/)

## 两个光口，两种收发器

QSFP1 接 4 路 GTY，QSFP2 接 4 路 GTM。[Taxi](https://github.com/fpganinja/taxi) 的 AU45N 示例开了 QSFP1。第二个口没法照抄，连收发器原语、复位和校准流程都不同。最后参考 [OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) 的双 CMAC 结构，两边的时钟和复位分开处理。每条 lane 跑 25.78125 Gb/s NRZ，两个 CMAC 各用一路 322.265625 MHz 时钟。

12 月 15 日在独立底板上烤机，两个口各插一只 Finisar `FTLC9559REPM`（100GBASE-SR4），中间接一根康宁 OM4 MPO-12 跳线。开测前两只模块都已经初始化。

| 2026-12-15 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| 线上速率 | 99.999992 Gb/s | 99.999992 Gb/s |
| 发送帧数 | 5,500,000,000 | 5,500,000,000 |
| 对端校验通过 | 5,500,000,000 | 5,500,000,000 |
| 内容错误 / FCS 错误 | 0 / 0 | 0 / 0 |
| FEC 已纠正 / 不可纠正码字 | 0 / 0 | 0 / 0 |

每帧 AXI 数据 8,192 字节，加上前导码、FCS 和帧间隔，按 8,216 字节算线速。两边各发了 3,615.040 秒。把[采样记录](d8/results/endurance_verified.txt)按时间对齐，能确认同时满载的部分至少有 **3,604.983 秒**。

上一版已经跑过半小时。想再多跑半小时，光改 Tcl 里的等待时间没用，发包器数够帧就停了。按这个帧长，100G 跑一小时要发将近 55 亿帧，32 位装不下。[发包器](d8/p9/src/sn1000_optical_test.sv)的主计数器加到了 33 位，帧序号也得跟着加一位，写进首拍。否则过了 2³² 帧，对面就会收到重复的序号。

![双口各收发 55 亿帧](d8/results/endurance.png)

## 一个插槽，两路 Gen4 x8

[原厂给的两种接法](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)是 Gen3 x16 和单路 Gen4 x8。扣掉线路编码开销，单向都只有约 126 Gb/s。两个光口一起往主机送数据，一条链路吃不下。

我当时看中的是 Gen4 x8 只占半个 x16 插槽，剩下八条 lane 正好给第二个口。于是把 `X0Y0` 和 `X0Y1` 两个 PCIe 硬核都用上，每个光口各接一套 QDMA。两路都跑到 Gen4 x8，扣掉编码开销，单向理论带宽合计约 252 Gb/s。[拆分方案与带宽计算](docs/pcie/)

第一次开机，Windows 只认出一个设备。进 BIOS 把对应插槽拆成 `x8+x8`，重启后[两个端点都出来了](d8/results/host-links.txt)。还有个容易接反的地方，逻辑口 0 对应挡板上的 QSFP2。

| 逻辑端口 | 挡板标记 | 主机硬核 | 主机接口 | 本地队列 |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |

两个端点共用插槽的 `PERST#`，都关了 FLR。控制接口跑 125 MHz。主机通路的帧长设为 64–1518 字节，和光口烤机用的长帧不同。

板载 Arm 和 FPGA 之间还单独留了一条 PCIe x8，不占插槽的 16 条 lane。等双 QSFP28 和 Windows 驱动做完，再动 Arm 这部分。

## 同一份位流，换回主机就没锁

头一天烤机，切换 FPGA 设计时板卡一直带电，两只光模块已经收到过退出低功耗模式的命令。换回主机后，两路 MAC 时钟都在跑，[盯了 30 秒](d8/results/host-optics.txt)，RX PCS 一直没锁，FEC 也没对齐。

于是加了个只读窗口，直接查板管。整机关机约 30 秒再开，没拔市电。FPGA 从 Flash 自动加载，主机能轮询两个端点的 BAR。[板管读回的状态](d8s1/)里，两只模块都在位，复位也放了，偏偏两个笼位的 `LPMode` 都是高电平。

[D8S2](d8s2/) 启动时逐个查模块、拉低 `LPMode`，再读回引脚状态。两只模块第一次读 ID 都报了 `0x05`，各重读一次就过了。两边的 GPIO 都从 `0x9C` 变成了 `0x99`。

同一份 D8S2，换个开机方式，结果差得挺多。

- **只让 FPGA 从 Flash 重载**，主机一直开着。先看 60 秒，另一次看 300 秒，两口都没掉锁，FEC 和符号错误计数都没动。
- **整机断电再开**，两口也锁住了，但 QSFP1 发往 QSFP2 这个方向一直在纠错，符号错误集中在 QSFP2 的 CH1。反向没出错，两边都没有不可纠正码字。

这几轮只看空闲链路，没发测试帧。冷启动后没动过接线，也没复位，分四次各看了约一分钟，纠正过的码字占比从 **48.84%** 降到 **44.80%、31.61%、22.06%**。每秒都有新增。这几个数是码字占比，不能拿来当 BER。[计数器增量和启动时序对照](d8s2/)

放着不动，纠错也会少。所以 [D8S3](d8s3/) 在同一次启动里给 QSFP2 的四路 GTM RX 发一次复位请求，前后各测 60 秒。[重开布线检查点复测](docs/development/#d8s3)，建立余量还是 19 ps，保持余量只有 1 ps。

这次重新开机，D8S3 从 Flash 自动加载，两路 PCIe 都协商到了 Gen3 x8。**重训前那一分钟，QSFP2 就已经没有纠错了。** 重训后的一分钟、随后双口单独观察的五分钟也都没出错。CH1 的问题没复现，没法判断重训有没有用。[这次只看了空闲链路](docs/development/#d8s3-restart)，没打流，也没确认交流电源是否断开。

### DS12 灭了也得量电压

有一次等到 DS12 黄灯熄灭，又连读了十次 VCCINT，十次都是 `0.721 V`。烤机那版按 0.85 V 模型跑时序，WNS 只剩 +0.023 ns，WHS 只剩 +0.004 ns。还有 18 项 Critical CDC 待复核。重新跑实现时也要核对外部复位、GPIO 和 UART 约束。板管固件暂时没改。[电压记录和排查过程](docs/bring-up/)

[上板读重训前后的计数](d8s3/#readback) · [Windows 双路 BAR2 读回与 BAR0 读写](docs/development/#bar2-s3)

## 编译 D8

要跑 QSFP2 接收端重启实验，直接用 [D8S3 构建脚本](d8s3/#编译-d8s3)。

[D8S4 队列排空实验](d8s4/) · 双端点 RTL、XSim 仿真和 bit 构建脚本。主机 DMA 还没上卡验证。

一小时烤机用的是原工程。重新克隆公开仓库后，Vivado 工程能建起来，双端点仿真也跑通了，完整的综合、布局布线和 bit 生成还没从头跑一遍。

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

个人独立开发，GPT-6.3 Astra 辅助。

请保留各文件的版权和许可标记。上游版本、修改内容和许可见 [NOTICE](NOTICE.md)。双层转接板单独提供加工文件。
