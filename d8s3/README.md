# D8S3 / P12 · 单独重启 QSFP2 接收端对照实验

<a id="english"></a>**[English →](README_EN.md)** · [项目首页](../README.md) · [D8 基线](../d8/) · [D8S2 初始化实验](../d8s2/) · [板级排障](../docs/bring-up/) · [开发日志](../docs/development/#d8s3) · [下一阶段 D8S4](../d8s4/)

[D8S2](../d8s2/) 那次断电开机后，QSFP2 接收端的符号错误集中在 CH1。没动光纤，也没做复位，过了约半小时，纠错码字占比自己就从 48.84% 降到了 22.06%。要是只在重训后测一次，很难说清是复位起了作用，还是多等了一会儿。

`D8S3`（源码快照 `P12`，镜像 `USERCODE` 为 `0x44385333`）把复位前后的对照放进**同一次 FPGA 启动周期**里自动完成，并在片上锁存四张独立的 256 位计数器快照：

1. **重训前基线窗口（60 秒）**：等两只模块都完成 `D8S2` 板管初始化（`s3_ready=1`）、两个光口连续稳定锁定满 `2 秒` 后，采集 60 秒空闲链路的起点与终点两张快照。
2. **单次 GTM RX 数据通路复位**：确认主机两路 DMA 与板载光口发包自测均处于空闲状态后，控制器向 `QSFP2`（逻辑口 `0`）的四路 GTM RX 数据通路发一次复位脉冲，在 `125 MHz` 下保持 `16` 拍。复位线不接两路 TX，也不接 PCIe，但对端在失锁重训瞬间仍可能短暂看到远端故障。
3. **重训后对照窗口（60 秒）**：确认看到 RX 复位响应、重新取得锁定并再次连续稳定满 `2 秒` 后，再采 60 秒空闲链路的起点与终点两张快照。

前后两个窗口只用各自内部的起止快照做 `mod 2³²` 差分，**绝不跨过中间那次复位脉冲相减**——GTM RX 复位有可能把 MAC 侧实时计数器清零，一旦跨窗口做减法，就会把计数器清零误当成纠错消失。还要留意一个硬核细节：片上控制器每轮上电只发一次复位请求，但 CMAC IP 内部自带一个 `750 ms` 对齐看门狗，超时未锁可能会自行追加重试；如果读回的 `relock_ms` 达到或超过 `750 ms`，单看控制器的请求标志并不能断定底层接收端实际复位了几次。

[首次实卡测试](../docs/development/#d8s3-restart)读到的是 **`BOTH_CLEAN`。重训前那一分钟，QSFP2 就已经没有纠错了。** 重新开机后 D8S3 从 Flash 自动加载，未确认市电是否完全断开。两路 PCIe 均协商到 Gen3 x8，QSFP2 重锁耗时约 2 ms。重训前后各 60 秒，每段各收到 1,171,875,000 个码字，纠正、不可纠正和四路符号错误增量均为零。随后另测 300 秒，两口也都没新增错误。

这次没有复现 CH1 故障，重训管不管用还看不出来。读回仿真里的 `CH1_TO_ZERO` 是刻意构造的计数变化。实卡全程只看空闲链路，没发测试帧。

## 编译 D8S3

所有命令均在**仓库根目录**执行。参考环境为 Python 3.10+ 与 Vivado 2026.2，需安装 `xcu26-vsva1365-2L-e` 器件支持包，并确认本机具备 `QDMA 5.1` 和 `CMAC UltraScale+ 3.1` 生成位流所需的许可。先加载 Vivado 环境（或通过 `--vivado` 传入可执行文件路径），输出目录选不带空格的纯 ASCII 短路径：

```sh
python -B d8s3/build.py out
```

[`build.py`](build.py) 首次运行时会自动拉取[两份固定版本的上游文件](../NOTICE.md)，并按 [`D8` 基线清单](../d8/p9/manifest.json) 与本目录的 [`overlay.json`](overlay.json) 逐项核对 SHA-256。无网环境可加 `--upstream out/p9` 复用 `D8` 准备好的源码树，或指向对应提交的 OpenNIC Shell 检出目录。

这里要把实验室增量流程和公开脚本区分开：开发机当时借用了 `D8S2` 的布线检查点做增量实现（实测布线后 `WNS +0.019 ns`、`WHS +0.001 ns`），而公开的 [`build.py`](build.py) **从头全量布局布线，不需要任何 `D8S2` 的 DCP 检查点**。另外，由于 Vivado 在同一进程内调 `open_run` 读取综合后 IP 约束时曾触发内存访问冲突，脚本特意把综合与网表链接拆成了两个独立进程。

构建通过后，到 `out/p12/r4/` 下取 `n6_44385333_lab.bit` 和配套的 `n6_44385333_lab.ltx`。构建脚本只生成本地文件，不连接硬件也不写 Flash。**上板前请先核实 `VCCINT` 稳定在 `0.85 V`**，排查背景见 [`../docs/bring-up/`](../docs/bring-up/)。

### 分段构建与检查报告

如果想在综合后先看中间网表或跑仿真，可以换用下面这组命令（首次运行指定新目录，后续续跑沿用同一目录）：

```sh
python -B d8s3/build.py out --until synth
python -B d8s3/build.py out --start route --until check
python -B d8s3/build.py out --start bit
```

| 阶段 | 脚本入口与工作内容 |
| --- | --- |
| `prepare` | [`prepare.py`](prepare.py) 组装并校验 `out/p12` 源码树，仅跑这一步无需 Vivado |
| `project` | 创建 Vivado 工程，核对两套主机 QDMA、88 项物理管脚和调试 IP 配置 |
| `synth` | [`flow/synth.tcl`](flow/synth.tcl) 生成 IP 并输出顶层综合检查点，随即关闭进程 |
| `route` | [`flow/link.tcl`](flow/link.tcl) 在新进程中执行 `link_design`、优化、全量布局布线，导出时序报告与 [RX 复位扇出审计](flow/audit_rx.tcl)（`s3_rx_paths.txt`） |
| `check` | [validate.py](validate.py) 核对实现报告，构建脚本再调用 Vivado 重开 `routed.dcp`，逐条复查 `TIMING-16` 相关路径。实验室这次复查了 371 条 QDMA 路径。 |
| `bit` | 续跑时先重做检查与 DCP 摘要比对，再由 [`flow/bit.tcl`](flow/bit.tcl) 导出 `.bit` 和 `.ltx`，校验器件型号、`USERID`（`0x44385333`）与 8 核调试探针拓扑 |

`out/p12/r4/` 下的 `placed.rpt` 只是布局后互连估值，最终签核看 `timing.rpt`，同目录还会生成 `route_status.rpt`、`bus_skew.rpt`、`pulse_width.rpt`、`drc.rpt`、`cdc_details.rpt` 和 `methodology_recheck.tsv`。校验器会以 `D8S2` 已知的 18 个 Critical CDC 目的端和 3 组 `TIMING-7` 时钟对作为基线拦截新增跨时钟告警，但原有的跨时钟路径每次重编后仍需人工复核。修改源码或约束后请换用新的输出目录。

<a id="readback"></a>

## 上板读回重训前后的计数

`D8S3` 的重训实验在每次 FPGA 启动后由硬件自动跑一轮，跑完的四张快照一直锁存在片上寄存器里——哪怕开机后再接 JTAG 也能完整读出，重复执行读回命令既不会再次触发 RX 复位，也不会清零计数器。

测试使用同一次构建产出的 `.bit` 和 `.ltx`。读回脚本按已从 Flash 自动启动的状态做前置检查：确认 `VCCINT` 处于 `0.85 V` 工作区间，两只光模块按[同卡 OM4 直连方式](../README.md#两个光口两种收发器)接好，两条主机 PCIe 链路均已在线，且主机 DMA 与板载发包自测均保持空闲（不测 DMA 吞吐）。在 Vivado Hardware Manager 中连接目标并选中对应的 `XCU26` 器件，将 Tcl Console 的工作目录切到**仓库根目录**后执行：

```tcl
source d8s3/readback/observe.tcl
::d8s3::readback out/p12/r4/n6_44385333_lab.ltx out/run01
```

每次采集必须指定一个不存在的新输出目录（如 `out/run01`）。[`observe.tcl`](readback/observe.tcl) 只在本地挂载 `.ltx` 探针元数据并发起只读事务，最多等待 `280 秒` 直到控制器进入终态，随后把 48 字的状态与快照窗口**连续读两遍**，分别写入 `trial.hex` 和 `trial_confirm.hex`，运行日志写入 `observe.log`（脚本只读 `GPR2` 的 14 字状态头，不导出板管 UART 抓包 RAM）。

如果想在读完四张硬件快照后继续盯一段双口实时计数，可以在末尾追加 `60` 或 `300`（单位为秒），例如 `::d8s3::readback out/p12/r4/n6_44385333_lab.ltx out/run02 300`。**这 5 分钟是通过 VIO 每秒轮询追加的独立实时观测，并不是片上存下的第三个硬件快照窗口**；重训前后的硬件快照依然固定各为 60 秒。

采完回到系统终端，在**仓库根目录**运行 [`report.py`](readback/report.py) 解码（若带了 5 分钟扩展采样则把路径换成 `out/run02`）：

```sh
python -B d8s3/readback/report.py out/run01
```

输出里的 `S3_PRE` 和 `S3_POST` 两行分别给出 `QSFP2` 重训前后 60 秒的已纠正码字数、总码字数、不可纠正码字数以及 `CH1..CH4` 四路符号错误增量。括号里的百分比是**已纠正码字占总码字的比例，不能当作比特误码率（BER）**。两个硬件快照窗口内部各自按 `mod 2³²` 计算起止差值；而追加的 60 秒或 300 秒 VIO 实时采样则按相邻一秒样本做 `mod 2³²` 差分累加，即使 5 分钟内 32 位码字计数器回绕两圈也能准确还原总量。快照里的符号错误增量只保留模 2³² 的余数，单靠首尾两张快照无法还原整圈回绕次数。

| 窗口判定 | 含义与解读边界 |
| --- | --- |
| `BOTH_CLEAN` | 重训前后两个窗口均无纠错或符号错误；当次启动未复现故障，无法据此评估重训效果 |
| `CH1_TO_ZERO` | 重训前有纠正码字、无不可纠正码字，符号错误只出现在 CH1。重训后各项错误增量均为零。单次结果不足以确定原因。 |
| `POST_ERRORS` | 重训后窗口仍存在纠错、不可纠正码字或其他通道错误 |
| `PRE_OTHER_ERRORS` | 重训前出现了非单纯 `CH1` 的错误模式，重训后窗口干净 |

解码脚本以非零状态退出（`S3_REVIEW_REQUIRED`）时，优先排查日志中的 `phase`、`error`、`issued`、`rx_seen`、`tx_seen` 和 `relock_ms`；读回超时，或者 `trial.hex` 与 `trial_confirm.hex` 除两路实时频率计外的任何字不一致，都会按失败拦截。脚本先打印窗口判定，再检查板管状态和可选的实时采样。即使看到 `BOTH_CLEAN`，也要看最终退出状态。

手头没有板卡甚至没装 Vivado 时，只要有 Python 3.10+（带 `tkinter`/Tcl）就能在仓库根目录离线自测整套读回与解码链路：

```sh
python -B d8s3/readback/test_observe.py
```

[`test_observe.py`](readback/test_observe.py) 用模拟的 JTAG AXI、SysMon 和 VIO 桩函数把 `observe.tcl` 和 `report.py` 从头跑通（包括慢速初始化、计数器跨 `2³²` 回绕、粘滞标志和超时负例）。需要说明的是，实验室实卡采集当时走的是内部连接封装脚本，仓库公开的 `observe.tcl` 入口目前仅通过了上述离线模拟验证。

## 离线 XSim 仿真

在**仓库根目录**执行。第一条命令仅用 Python 核对本地源码哈希与构建驱动状态机（[`test_build.py`](test_build.py) 可另外单跑模拟构建序列）；第二条调用 Vivado XSim（已在 2026.2 验证，未加载环境时可加 `--vivado` 指向含 `bin` 与 `data` 的安装根目录）依次跑完全部三项测试，也可在末尾传入单项名称单跑：

```sh
python -B d8s3/sim/run.py check
python -B d8s3/sim/run.py
```

| 用例参数 | 测试台与覆盖范围 |
| --- | --- |
| [`rx`](sim/s3_tb.sv) | 并行跑 13 个场景，覆盖 16 拍复位脉宽、主机/光测互锁、测量期失锁、粘滞状态及各阶段超时 |
| [`readback`](sim/readback_tb.sv) | 驱动模拟计数器跨过 `2³²` 回绕，经跨时钟域握手锁存四张快照，在读通道反压下连读两遍 48 字 AXI 窗口并由 [`sim/check.py`](sim/check.py) 校验（测试向量特意注入“重训前 `CH1` 有错、重训后归零”以覆盖解码分支，属于合成激励而非实卡记录） |
| [`uart`](sim/uart_tb.sv) | 50 MHz 时钟、每比特 434 拍，缩短命令间隔；用公开 RTL 接收谓词动态构造合成回包，故意让首模块首次读 ID 失败一次，验证重试、双笼通过后拉高 `s3_ready` 以及复位撤销（因回包由 RTL 谓词反推，不替代历史实卡抓包对命令表的独立核验） |

## 源码结构与许可

本目录直接给出相对 [`D8`（`P9`）](../d8/p9/) 替换的全部 **6 个文件**（含 [`script/n6_config.tcl`](script/n6_config.tcl) 中的 `0x44385333` 版本标识），组装时直接覆盖在 `D8` 基线上，无需先叠加 `D8S1` 或 `D8S2`：

- [`src/open_nic_shell.sv`](src/open_nic_shell.sv) 将 [`src/d8_management.sv`](src/d8_management.sv) 输出的双模块初始化完成信号 `s3_ready` 接入板级控制与 AXI 只读窗口 [`src/n6_board.sv`](src/n6_board.sv)（内含 `s3_ctrl` 状态机与 `board_readout`）。
- 单次 RX 复位脉冲 `s3_pulse` 仅连往逻辑口 `0`（`QSFP2`），经 [`src/cmac_subsystem/cmac_subsystem.sv`](src/cmac_subsystem/cmac_subsystem.sv) 送入 [`src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv`](src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv) 的 `gtwiz_reset_rx_datapath`，快照采样模块 `s3_capture` 也附在该封装文件末尾。[sim/run.py](sim/run.py) 跑 RX 仿真时，从 `n6_board.sv` 提取 `s3_ctrl`，从 CMAC 封装提取 `s3_capture`。

若只需单独拼出完整源码树而不启动 Vivado，可在仓库根目录运行 `python d8s3/prepare.py out/p12 --upstream out/p9`。本目录文件延续上游与项目对应模块的 [`Apache-2.0`](../LICENSES/Apache-2.0.txt) / [`CERN-OHL-S-2.0`](../LICENSES/CERN-OHL-S-2.0.txt) 许可归属，详见 [`../NOTICE.md`](../NOTICE.md)。
