# D8 / P9 R4 · 单槽双端点 PCIe x8 基线

<a id="english"></a>**[English →](README_EN.md)** · [项目首页](../README.md) · [编译步骤](../README.md#编译-d8) · [PCIe 拆分方案](../docs/pcie/) · [板级排障](../docs/bring-up/) · [开发日志](../docs/development/) · [后续诊断 D8S1](../d8s1/)

D8 把 SN1000 的两个 100G 光口分别接到两套独立的 PCIe x8 端点上。要编译这版设计，先看首页的[环境要求与构建命令](../README.md#编译-d8)。

[**P9**](p9/) 是 D8 的源码快照，**R4** 是拿去跑双口一小时长测的布线版本（`USERID=0x4E364438`）。同一份源码还跑了 R5，保持余量多了 5 ps，建立余量却只剩 4 ps。最后我选了建立余量有 23 ps 的 R4 上板。

后来的 D8S1 到 D8S4 依次加了板管诊断、模块自动初始化、QSFP2 接收端重训和 C2H 停队排空逻辑。实卡主机 DMA 收发用的是 [D8S4](../d8s4/)。下面这一小时长测由 FPGA 自己发包、验包。

## 源码入口与构建边界

给 [build.py](build.py) 指定一个不含空格的纯 ASCII 短路径。脚本在输出目录下另建 `p9/` 工作区，不连板卡，也不写 Flash。

[输入清单](p9/manifest.json)列出 100 项文件的 SHA-256。仓库里有 98 项，`prepare` 阶段从固定的 OpenNIC Shell 提交获取另外两份原文件 `cms_subsystem.sv` 和 `qdma_subsystem_c2h_ecc.tcl`。离线构建时可用 `--upstream` 指向提前准备好的上游目录，见 [NOTICE](../NOTICE.md)。

参考环境是 Vivado 2026.2，需要安装 `xcu26-vsva1365-2L-e` 器件包并具备相应的 IP 许可。两套主机 QDMA 5.1（`d8_host0`、`d8_host1`）、预留给 Arm 的 QDMA、两套 CMAC UltraScale+ 3.1、SysMon、AXI 跨时钟桥、交叉开关和 C2H ECC 等由 Vivado 在本地生成。

从公开仓库全新克隆后，跑通了 [Vivado 工程生成](results/project.txt)和[双端点 XSim 仿真](results/simulation.txt)。[归档](results/)里的布线时序和实卡数据来自原工程 R4。[原始 R4 产物的离线检查](results/implementation.txt)也通过了。公开版还没从头跑完综合、布局布线、生成位流再上板长测的全流程。

顺着顶层 [`open_nic_shell.sv`](p9/src/open_nic_shell.sv) 往下看，插槽的 16 条主机 PCIe 通道被拆成两组 `x8`，分别送进两个结构对称的端口实例，核心改动集中在 [`p9/src/utility/`](p9/src/utility/) 的四个模块：

| 模块 | 职责说明 |
|---|---|
| [`d8_endpoint`](p9/src/utility/d8_endpoint.sv) | 单端口主机端点与控制面。集成 QDMA、C2H 和包适配器，提供独立的 16 MiB `BAR2` 寄存器窗口（`ARM`、`GO` 两步启动，`STOP` 单独停队、CMAC 只读状态映射、64–1518 B 帧长检查与在途收包计数），并在硬件上阻断主机 MMIO 对光口控制面的写操作。 |
| [`d8_qdma`](p9/src/utility/d8_qdma.sv) | QDMA IP 封装与本地时钟/复位桥。按端口号实例化 `d8_host0` 或 `d8_host1`，由本端 250 MHz 数据流时钟二分频产生 125 MHz 控制时钟，并在复位释放窗口内门控 AXI-Lite CDC 与数据流握手，防止复位前的残留拍进入 QDMA。 |
| [`d8_c2h`](p9/src/utility/d8_c2h.sv) | 单队列卡到主机（C2H）通路。针对每端点单 `PF0` / 单 `QID 0` 去掉了多队列轮询仲裁，计算 512 位载荷 CRC32 与控制字段 ECC，并用 43 位同步 FIFO 缓存队列号、包序号和长度以拼装 8 字节完成项。 |
| [`d8_path_epoch`](p9/src/utility/d8_path_epoch.sv) | 核对本端发送通路是否排空。分别管理 250 MHz 数据域与 322.265625 MHz MAC 域的使能释放与静默间隔，通过 12 位格雷码跨时钟域比对已接收与已发出的 TX 帧数，判断送往 CMAC 的包是否已发完。 |

顶层、端点、QDMA 和 C2H 逻辑是在 [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) 基础上改的。[Taxi](https://github.com/fpganinja/taxi) 提供同步模块和相关时序脚本。[光口发包与校验逻辑](p9/src/sn1000_optical_test.sv)采用 CERN-OHL-S-2.0。各文件的来源、许可和例外见 [NOTICE](../NOTICE.md)。

## 端口映射、时序余量与上板前检查

SN1000 上的 `XCU26` 给两个光口接了不同家族的收发器，而且逻辑端口号与挡板丝印是反过来的，插拔光纤或核对端点时按下表对齐：

| 逻辑端口 | 挡板丝印 | 收发器与速率 | CMAC 时钟 | PCIe 硬核与通道 | 主机接口与本地队列 |
|---|---|---|---|---|---|
| `PORT 0` | `QSFP2` | 4 × GTM @ 25.78125 Gb/s NRZ | 322.265625 MHz | `PCIE4CE4_X0Y1` · 插槽 `[7:0]` | `PF0` · `QID 0` · 512 bit @ 250 MHz |
| `PORT 1` | `QSFP1` | 4 × GTY @ 25.78125 Gb/s NRZ | 322.265625 MHz | `PCIE4CE4_X0Y0` · 插槽 `[15:8]` | `PF0` · `QID 0` · 512 bit @ 250 MHz |
| 板载 Arm（预留） | 板内互连 | — | — | `PCIE4CE4_X0Y2` · 板内 `[23:16]` | 独立参考时钟与复位，业务未开发 |

两个主机端点均按 **PCIe Gen4 x8** 配置，关闭 FLR，共用插槽物理 `PERST#`（带宽拆解见 [`../docs/pcie/`](../docs/pcie/)）。板载 Arm 的 `x8` 走独立板内通道（[`d8_arm.sv`](p9/src/d8_arm.sv)），不占主机插槽的 16 条 lane。当任一主机端点链路在线或激活数据通路时，板载光口测试流发生器会被硬件互锁自动封锁。

> **上板前先核实 `VCCINT` 稳定在 `0.85 V`。** `R4`（共布通 `510,629` 条网络，见 [`results/implementation.txt`](results/implementation.txt)）按 `-2L` 的 `0.85 V` 器件模型收敛，`WNS` 仅 **+0.023 ns**，`WHS` 仅 **+0.004 ns**，`WPWS` 为 **0.000 ns**，另有 **18 项 Critical CDC**（涉及复位同步与 CMAC 内部跨时钟路径）待人工复核。同一张卡曾在 `DS12` 黄灯熄灭后连续十次读到 `0.721 V`，电压不符时切勿加载位流或打流，排查记录见 [`../docs/bring-up/`](../docs/bring-up/)。

## 2026-12-15 · 独立底板上的 OM4 双口长测

主机驱动还没写好前，先把卡插在独立底板上验证双口全双工线速能力：两个笼位各装一只已初始化的 Finisar `FTLC9559REPM`（100GBASE-SR4），用一根康宁（Corning）OM4 12 芯 MPO 跳线同卡对接，主机 PCIe 链路与 DMA 通路全程关闭。每帧在 AXI-Stream 上承载 `8,192` 字节数据。折算物理线速时计入前导码、FCS 和帧间隔，按每帧 `8,216` 字节计算。

两路发包器各自持续发送 `3,615.040` 秒（目标每方向 55 亿帧，为此主帧计数器和首拍序号均扩为 33 位）。由于 JTAG 只能顺序轮询两个端口，中途直接拿同轮两个瞬时读数相减会把轮询时差误当成丢包。测试通过 `725` 组带时间戳的采样确认双向同时满载重叠至少 **`3,604.983` 秒**，并在两边停发、排空流水线后交叉核对收发总数：

| 方向 | 发送帧 | 对端校验通过 | FCS 错误 | 估算线速 |
|---|---:|---:|---:|---:|
| QSFP1 → QSFP2 | 5,500,000,000 | 5,500,000,000 | 0 | 100.00 Gb/s |
| QSFP2 → QSFP1 | 5,500,000,000 | 5,500,000,000 | 0 | 100.00 Gb/s |

全程实测 `VCCINT` 稳定在 `0.847–0.853 V`，两个方向的内容校验错误、FCS 错误、四路符号错误增量以及 RS-FEC 已纠正与不可纠正码字增量全部为 **`0`**（完整摘要见 [`results/endurance_verified.txt`](results/endurance_verified.txt)，面板截图见 [`results/endurance.png`](results/endurance.png)）。在仓库根目录无需 Vivado、只用 Python 标准库即可重放全部 [`725` 组原始采样](results/counters.txt)：

~~~sh
python -B d8/results/verify.py
~~~

[`results/verify.py`](results/verify.py) 按标称 `322.265625 MHz` MAC 时钟折算出的线速为 `100.000000 Gb/s`，原始记录为 `99.999992 Gb/s`。

综合生成 IP 网表后，可以用[双端点测试脚本](sim/test.py)。在仓库根目录运行 `python d8/sim/test.py D:/d8`，用接口模型代替 QDMA IP，检查双端点启停和单端重启。405 次模拟 `BAR2` 读取里还特意让计数器在读取中途更新，检查软件能否丢弃前后不一致的快照。

这一小时满载长测是在写入配置 Flash 之前跑的，而且开测前两只光模块在带电切换位流期间一直保持着已初始化状态。将 `R4` 写入 FPGA 配置 Flash 后，我单独验证了 Flash 启动和每方向 `16,384` 帧的双口短测（[`results/smoke_verified.txt`](results/smoke_verified.txt)）。

## 2026-12-16 · Windows 认出两个端点，光口却都没锁

第二天把同一张固化了 `D8` 的卡装回测试主机。起初 Windows 只识别出一个 PCIe 设备。进主板 BIOS 将对应 x16 插槽设为 `x8+x8` 拆分后，系统枚举出两个独立的端点，均协商在测试平台支持的上限 **Gen3 x8**（端点能力均声明为 Gen4 x8，快照见 [`results/host-links.txt`](results/host-links.txt)），两侧 `BAR2` 只读轮询均正常。双 Gen4 x8 实际协商、主机内存 DMA 吞吐和 Windows 网络接口在 `D8` 基线上均未验证。

但此时两个光口都没能建链。连续 [`30.006` 秒的光口采样](results/host-optics.txt)（每口 31 次观测）显示，两路 CMAC 时钟都在约 `322.266 MHz` 正常运行，两侧却始终没有 PCS 块锁定和 FEC 对齐，接收码字一直停在 `0`，VIO 还抓到了平均间隔约 `750 ms` 的周期性 RX 复位活动。

底板上切位流时整卡一直带电，光模块早就初始化过了。换回主机重新上电，D8 的 BAR2 看得到接收端没锁，却看不到笼位的管理引脚。下一版 [D8S1 / P10](../d8s1/) 加了只读窗口，直接向板管查这几个引脚。
