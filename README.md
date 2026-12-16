# Alveo SN1000 双口 100GbE 自研 FPGA 固件

## [English README · Alveo SN1000 FPGA Firmware — Dual 100GbE + Dual PCIe x8 →](README_EN.md)

[编译](#编译-d8) · [板级排障与 VCCINT 踩坑](docs/bring-up/) · [GTY 眼图与 GTM 采样](docs/development/eye2/receivers.png) · [开发日志](docs/development/) · [顶层 RTL](d8/p9/src/open_nic_shell.sv) · [烤机计数](d8/results/endurance_verified.txt)

我想在 Windows 下把这张 SN1000 当双口 100G 网卡用。翻到 Xilinx 2022 年的 [DS989 v1.4](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)，同一张表里，硬件规格写着 2×100G QSFP28，100GbE 却只支持 Port 1。

驱动还没写好，就先拿一根光纤把卡上的两个口接起来，直接在 FPGA 里发包、验包。**两边同时跑满 100G，跑了一个多小时。每边发了 55 亿帧，110 亿帧逐帧校验全过。** 第二天装回主机，Windows 认出了两个 PCIe 端点，两个光口倒是一个都没锁上。

[![SN1000 双口 100G 架构图，主机双 Gen4 x8，当前实测双 Gen3 x8，板载 Arm 预留 x8](docs/pcie/sn1000-pcie.png)](docs/pcie/sn1000-pcie.svg)

**烤机时没开主机 DMA。** 图里两路 PCIe 都按 Gen4 x8 设计，这台机器上实际跑的是双 Gen3 x8。双 Gen4 x8 和主机侧 200G DMA 吞吐还没测。

> **上板先量 VCCINT。** 同一张卡上读到过 0.72 V 和 0.85 V。D8 只在 0.85 V 下做过时序分析和实测。电压没确认稳在 0.85 V 之前，先别加载这版固件或打流。[板级排障记录](docs/bring-up/)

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

我当时想，Gen4 x8 只占半个插槽，剩下八条 lane 正好给另一个口。于是把 `X0Y0` 和 `X0Y1` 两个 PCIe 硬核都用上，每个光口各接一套 QDMA。两路都能协商到 Gen4 x8 的话，单向理论带宽合计约 252 Gb/s。[拆分方案与带宽计算](docs/pcie/)

第一次开机，Windows 只认出一个设备。进 BIOS 把对应插槽拆成 `x8+x8`，重启后[两个端点都出来了](d8/results/host-links.txt)。还有个容易接反的地方，逻辑口 0 对应挡板上的 QSFP2。

| 逻辑端口 | 挡板标记 | 主机硬核 | 主机接口 | 本地队列 |
|---|---|---|---|---|
| PORT 0 | QSFP2 | X0Y1 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |
| PORT 1 | QSFP1 | X0Y0 | PF0 · 512 位 AXI Stream @ 250 MHz | 0 |

两个端点共用插槽的 `PERST#`，都关了 FLR。控制接口跑 125 MHz。主机通路的帧长设为 64–1518 字节，和光口烤机用的长帧不同。

板载 Arm 和 FPGA 之间还单独留了一条 PCIe x8，不占插槽的 16 条 lane。等双 QSFP28 和 Windows 驱动做完，再动 Arm 这部分。

## 同一份固件，换回主机就没锁

头一天烤机，切换 FPGA 设计时板卡一直带电，两只光模块已经收到过退出低功耗模式的命令。换回主机后，两路 MAC 时钟都在跑，[盯了 30 秒](d8/results/host-optics.txt)，RX PCS 一直没锁，FEC 也没对齐。

于是加了个只读窗口，直接查板管。整机关机约 30 秒再开，没拔市电。FPGA 从 Flash 自动加载，主机能轮询两个端点的 BAR。[板管读回的状态](d8s1/)里，两只模块都在位，复位也放了，偏偏两个笼位的 `LPMode` 都是高电平。

[新版固件](d8s2/)启动时会逐个检查模块，拉低 `LPMode` 再读回。串口仿真和顶层综合已通过。布线后建立余量 19 ps，保持余量 4 ps，最小脉宽裕量是 0 ps。重新打开 DCP 复查后，时序和布线结果都对得上。QDMA 路径和烧录文件都检查过了，回退包也通过了离线验证。换镜像前复测了 D8S1，两路 PCIe 都是 Gen3 x8，VCCINT 稳在 0.847–0.850 V。

D8S1 的 40 MiB 备份逐字节比对通过。D8S2 写入 Flash 后，独立读回的 40 MiB 也和预期一致。随后用 SmartLynq 触发了一次 FPGA 重载，连续三次读到 D8S2 的标识 `0x44385332`。主机没重启。

这次从 GPR2 读到，两只 FTLC9559REPM 的 GPIO 都从 `0x9C` 变成了 `0x99`，两路 **LPMode 都拉低了**。两口第一次读模块 ID 都碰到 `0x05`，各重读一次就过了。

**两个口都锁住了。** D8S2 从 Flash 重载后，分两次看空闲链路。第一轮 60 秒，两口各锁定 61/61 次。另测 300 秒，两口各锁定 301/301 次。两轮的 FEC 纠正、不可纠正码字和四路符号错误增量全为零。期间没发测试帧，D8S2 吞吐还没测。[双口计数](d8s2/)

随后整机断电再开机，Windows 重新认出了两个端点，分别挂在不同的根端口下，都是 **Gen3 x8**。没发重载命令，D8S2 就从 Flash 自动启动了，两路 LPMode 都是低电平。

**冷启动、双端点枚举和退出低功耗都通过了，光路质量没过。** 同一次冷启动后，分四段看 QSFP1 → QSFP2 的空闲链路。没重启接收端，纠正码字占比从 48.84% 降到 44.80%、31.61%，开机约半小时后又降到 22.06%。这是码字占比，不能当作 BER。四段里每个采样间隔都有新增纠错，错误集中在 QSFP2 接收 CH1。反向没有新增纠正码字，双向新增不可纠正码字均为零。断电前的两轮空闲观测没有出现这种情况。两次启动发给板管的 71 条请求逐字节相同，CH1 持续纠错的原因还没查清。[分通道计数和启动记录对照](d8s2/)

[D8S3 源码、构建脚本和仿真](d8s3/) 已公开。这版只重启一次 QSFP2 的四路 GTM 接收通路，前后各测 60 秒空闲链路。顶层综合已通过，布线后时序和实卡结果还没出来。

### DS12 灭了也得量电压

有一次等到 DS12 黄灯熄灭，又连读了十次 VCCINT，十次都是 `0.721 V`。烤机那版按 0.85 V 模型跑时序，WNS 只剩 +0.023 ns，WHS 只剩 +0.004 ns。还有 18 项 Critical CDC 待复核。重新跑实现时也要核对外部复位、GPIO 和 UART 约束。板管固件暂时没改。[电压记录和排查过程](docs/bring-up/)

## 编译 D8

要跑 QSFP2 接收端重启实验，直接用 [D8S3 构建脚本](d8s3/#编译-d8s3)。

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
