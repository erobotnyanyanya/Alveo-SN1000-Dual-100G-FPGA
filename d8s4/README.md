# D8S4 / P13 · 双端点 C2H 队列排空实验

<a id="english"></a>**[English →](README_EN.md)** · [项目首页](../README.md) · [D8 基线](../d8/) · [D8S3](../d8s3/) · [板级排障](../docs/bring-up/) · [开发日志](../docs/development/)

看 C2H 波形时，把数据和完成项（CMPT）两路放在一起看。数据这边，带 `TLAST` 的最后一拍已经握手了，另一边的 `TREADY` 可能还拉着低电平。两路可以各自反压。要是光看数据口空了就回 `STOP` 成功，驱动拆接收队列时，最后一帧的完成项可能还没送进 QDMA。

收到 `STOP` 后，[端点](src/utility/d8_endpoint.sv)不再接新帧，传到一半的帧继续传完。每接下一帧的第一拍，`outstanding` 加一。QDMA 收下一个普通完成项，计数减一。等计数归零、发往 CMAC 的数据走完、C2H 数据口和完成项口都空下来，端点再检查有没有 DMA 错误。正常才发 marker。

### 这 64 字节不走光口

每轮排空，[C2H 通路](src/utility/d8_c2h.sv)只往本端 QDMA 送一个 marker，512 位总线一拍送完。`inject` 随数据经过寄存器切片，送到 `c2h_ctrl_marker`，同时也参与控制字段的 ECC 计算。

QDMA 收下这一拍时，包序号和 marker 标志一起写入完成项 FIFO。FIFO 从 43 位加到 44 位，多出来的最高位就用在这里。读到 marker 时，逻辑拉高完成项侧的 marker 信号，把带包序号的 token 填进完成项。这笔握手不扣减 `outstanding`。

### 两边都用 QID 0，各等各的应答

双口交叉仿真里，两边各收了 255 帧，接着发出的 marker 都是 `ID 256`。测试故意让第二路晚回 `QSTS`。第二路多等了 3,000 个本地时钟周期，期间它的 STOP 必须保持挂起，第一路可以先停。

每个端点都有独立的 PCIe 硬核、QDMA 和 PF0，各跑各的 250 MHz 数据时钟。[QDMA 封装](src/utility/d8_qdma.sv)把 `QSTS` 直接接回本端控制器。两边的队列号和包序号都相同，应答也不会串到另一路。

只有 `opcode=0` 的有效应答才参与匹配。控制器核对队列号、端口号、token 和低三位状态。应答最早可以和 marker 完成项同拍握手。端点随后撤掉通路使能，等静默计数走完，再把 `STOP` 成功应答同步到 125 MHz 的 BAR2 寄存器域。

**短暂反压可以等。** 发送 marker、等待载荷和完成项握手、等待应答这四个状态共用一个看门狗，切换状态不会重新计时。超时、应答过早、重复或字段不符都会锁存失败，补一个正确应答也没用。排空时如果 QDMA 报告 C2H 丢包或状态错误，端点也会中止这次操作并拒绝 `STOP`。

注意两个计时起点。普通完成项若一直等不到 `TREADY`，`outstanding` 无法清零，marker 还没发起。这一段没有独立的 RTL 超时。marker 启动后，`WATCH=23` 在 250 MHz 下覆盖约 33.55 ms，仿真推迟 3,000 拍相当于 12 µs。实验驱动 0.9.6.9 给每端整个 STOP 的轮询预算约 40 ms，两段共用。主机超时后需要保留映射，不能凭超时推断 DMA 已经停止。

主机回收队列前，仍要检查 QDMA 队列错误状态和写回环的归属。

## 实卡构建、上电基线与实验驱动进展

> **上板前先看 [`VCCINT` 排障记录](../docs/bring-up/)，确认核心电压稳定在 `0.85 V`。** `D8S4`（源码快照 `P13`，镜像 `USERID` `0x44385334`）仅在 `0.85 V` 工作点下做过时序签核与上板测试。

### 1. 布线复核、Flash 固化与上电观察

实验室 `D8S4` 工程已完成离线构建；[重开布线检查点复核](../docs/development/#d8s4-route)确认全设计建立余量 `WNS` 为 **`+0.019 ns`**（19 ps），保持余量 `WHS` 只有 **`+0.001 ns`**（1 ps），`371` 条 QDMA 路径复测全部通过，原有的 `18` 个 Critical CDC 目的端仍保留待人工复核。

在完成[升级前的 `D8S3` 60 秒空闲链路基线检查](../docs/development/#d8s4-preflight)后，`D8S4` 已写入 FPGA 配置 Flash，[独立读回的前 `40 MiB`](../docs/development/#d8s4-flash) 与预期载荷及保留的末扇区尾部逐字节一致。[整机关机再上电后](../docs/development/#d8s4-boot)，`D8S4` 从 Flash 自动加载，两个主机端点均枚举并协商在 **Gen3 x8**（设计目标为双 Gen4 x8）。上电后的 60 秒空闲观察期内两口均无新增错误，其中 `QSFP1` 的不可纠正码字累计计数首尾均为 `3`（产生时刻不明）；更换驱动前主机曾出现过一次未查明原因的 `0x50` 蓝屏。[后续一次重启后的两轮 60 秒空闲观察](../docs/development/#d8s4-idle-recheck)同样无新增错误，但 `QSFP1` 首笔采样中已带有先前的失锁标志、累计 `4,009` 个已纠正码字和 `15` 个不可纠正码字，主机数据通路保持关闭，该口仍标为待复查。

### 2. 主机寄存器与实验版 Windows 驱动分层验证

两个端点先通过了只读诊断驱动 `UMDF 0.8.5.0` 的 [`BAR0` 与 `BAR2` 读回核验](../docs/development/#d8s4-umdf)，随后在实卡上按步推进实验版内核驱动测试（驱动仍在调试中，未随本仓库发布，尚不能作为常规网卡使用）：

| 阶段版本 | 验证范围 | 实测现象与停顿边界 |
|---|---|---|
| [`KMDF 0.9.4`](../docs/development/#d8s4-kmdf) | 双端点驱动加载与缓冲区管理 | 两端分配公共缓冲区后，由 **CPU** 在两端缓冲区之间双向各对拷一帧 64 B 数据，内容校验与逆序释放通过；**未启用 FPGA 硬件 DMA**。 |
| [`KMDF 0.9.5`](../docs/development/#d8s4-first-dma) | 首次实卡硬件 DMA 单帧收发 | 硬件 DMA 双向各传一帧 64 B，对端接收载荷逐字节吻合；但 `PORT0` 在发完成确认（ACK）前检查完成上下文时发现 `W4` 与预期不符（未记录实际回读值），测试当即停止，两端保留映射，ACK、marker 排空和资源释放均未执行。 |
| [`KMDF 0.9.6.0`](../docs/development/#d8s4-cq-ack) / [`0.9.6.1`](../docs/development/#d8s4-rx-w1) | 单帧完成项 ACK 与 `STOP` marker | 硬件 DMA 双向各一帧 64 B 校验通过，**两端均通过了 CQ ACK 与 `STOP` marker 检查**。`0.9.6.1` 停队后两端 TX 状态与 credit 计数均归零，但对 `PORT0` 执行上下文失效后其 `RX W1`（C2H 硬件状态字）仍为 `0x300`，`PORT1` 未走到最终检查，两端维持映射。 |
| [`KMDF 0.9.6.2` 离线模型](../docs/development/#d8s4-255-model) | 单批 255 帧模型与首帧前采样 | 离线模型将每方向帧数固定为 `255` 帧，并在发首帧前先采一次 RX 状态作停队对照。 |
| [`KMDF 0.9.6.2` 实卡测试](../docs/development/#d8s4-255-hardware) | 双 Gen3 x8 实卡单批 255 帧 DMA | 两个方向各由硬件 DMA 发出一批 `255 × 64 B` 报文，**合计 `510` 帧及对应的 `510` 个完成项全部校验通过**；两端 `CQ ACK` 均推进到 `255`，`STOP` marker 检查均通过，硬件 RX 描述符取用索引走到 `255` 且 credit 计数归零。但停队后首个端点的 **`RX W1` 仍为 `0x300`**，另一端尚未走到最终检查，两端保留 DMA 映射且禁止自动重试。 |

### STOP 通过后，RX W1 仍是 0x300

[KMDF 0.9.6.3 离线回归](../docs/development/#d8s4-staged-go)已通过。每端在同一轮 `GO` 内累计发到 1、32、128、255 帧时分别校验。

[KMDF 0.9.6.3 实卡分段测试](../docs/development/#d8s4-staged-board)在双 Gen3 x8 上每方向各传 255 帧，510 个载荷和对应完成项全部匹配。两端 ACK 和 STOP marker 均通过。首帧时 RX W1 从 `0x200` 变为 `0x300`，最后仍为 `0x300`。排空未确认，队列环回绕和持续吞吐待测。

[0.9.6.4](../docs/development/#d8s4-writeback-board) 调整了接收写回和末项检查。510 帧校验通过，两端 CQ ACK 和 STOP 均通过，FEC 无新增错误。两端 RX W1 仍为 `0x300`。

[KMDF 0.9.6.5 实卡测试](../docs/development/#d8s4-prefetch-board)在双 Gen3 x8 上双向各传 255 帧，每帧 64 字节。510 帧校验和两端 CQ ACK、STOP 均通过。关闭低延迟预取后三项计数对齐，RX W1 仍为 `0x300`。排空未确认，两端 DMA 缓冲区都保留了，持续吞吐待测。

0.9.6.5 中，`credits / fetched / fetch CIDX` 从 `303 / 279 / 255` 对齐到 `255 / 255 / 255`。0.9.6.6 按 PG302 的失效顺序逐轮记录 RX 状态，满足条件时额外做 1 秒只读观察。[0.9.6.7](../docs/development/#d8s4-recovery-model) 增加了同一次开机内复查挂起队列的逻辑，模拟双端重建队列，最多跑 16 个批次。

[KMDF 0.9.6.7](../docs/development/#d8s4-recovery-board) 首次上机，510 帧校验通过，两端 CQ ACK 和 STOP marker 均通过。两端各读 110 次 RX W1，均为 `0x300`。延后三次复查仍未确认排空，保留双端映射，未执行队列重建和驱动卸载。

[0.9.6.8](../docs/development/#d8s4-wrap-model) 每端追加第 256 帧。[实卡双向 512 帧](../docs/development/#d8s4-wrap-board) 全部校验通过，两端 CQ ACK 都到 256，STOP 均通过。描述符索引回绕、credit 归零后，两端各 110 次读回和三次延迟恢复仍见 RX W1 为 `0x300`。两端缓冲区继续保留。QSFP1 有历史失锁标志，保留 `S4_REVIEW_REQUIRED`。

[KMDF 0.9.6.9](../docs/development/#d8s4-clear-board) 把接收队列软件上下文的 `INV` 换成 `CLEAR` 后，两端 RX W1 都回到了 0。驱动释放缓冲区，原地重建队列再跑一轮。每轮每端收发各 256 帧，每帧 64 字节，两轮双向共 1,024 帧全部校验通过。

NDIS 联网、双 Gen4 x8 协商和持续吞吐还没测。

## 编译

所有命令均在**仓库根目录**执行。参考环境为 Python 3.10+ 与 Vivado 2026.2，需安装 `xcu26-vsva1365-2L-e` 器件支持包，并备好 `QDMA 5.1` 和 `CMAC UltraScale+ 3.1` 生成位流所需的许可。加载 Vivado 环境后（或加 `--vivado` 指定路径），传入一个不带空格的纯 ASCII 短输出目录：

~~~sh
python -B d8s4/build.py out
~~~

[构建脚本](build.py)以 [`D8`（`P9`）](../d8/p9/) 为底，继承 [`D8S3`](../d8s3/) 的 4 个文件（顶层 `open_nic_shell.sv`、板管 `d8_management.sv` 及两份 CMAC 封装），再叠加[`D8S4`（`P13`）改动过的 5 个文件](overlay.json)。首次运行会自动拉取[两份固定版本的上游文件](../NOTICE.md)；离线环境可加 `--upstream out/p9` 复用已准备好的 `D8` 源码树，或指向对应提交的 OpenNIC Shell 目录。工程从头全量布局布线，不需要旧版本的 DCP 检查点。构建产物 `n6_44385334_lab.bit` 和同名 `.ltx` 输出在 `out/p13/r4/` 下，脚本全程不连接硬件。

如果想在综合跑完后先跑一轮 XSim 仿真，再继续布局布线和导出位流，从一个全新的输出目录起按顺序执行下面四条命令：

~~~sh
python -B d8s4/build.py out --until synth
python -B d8s4/sim/run.py all
python -B d8s4/build.py out --start route --until check
python -B d8s4/build.py out --start bit
~~~

[build.py](build.py) 另起一个 Vivado 进程执行 [link_design](flow/link.tcl)，在优化前核对两套独立的 `d8_marker` 实例。布局估值看 `placed.rpt`，布线后时序看 `timing.rpt`，同时检查 `route_status.rpt`、`cdc_details.rpt` 和 `methodology_recheck.tsv`。[报告校验](validate.py)通过后，构建脚本调用 Vivado 重开 `routed.dcp`，逐条复查 QDMA 的 `TIMING-16` 路径。原有的 18 个 Critical CDC 目的端和 3 组 `TIMING-7` 时钟对仍需人工复核。

## 仿真

无需启动 Vivado，只用 Python 即可核对仓库内的源码 SHA-256 哈希、合成帧与完成项校验逻辑以及构建驱动的断点续跑与异常拦截：

~~~sh
python -B d8s4/sim/run.py check
python -B d8s4/test_build.py
~~~

单测控制器可直接用 XSim 跑 `python -B d8s4/sim/run.py fsm`。只有 `ports` 和 `wire` 需要先跑到 `synth` 生成 IP。[sim/run.py](sim/run.py) 默认从 `out/p13` 读取构建产物，换目录时用 `--build DIR` 指定 `p13` 的父目录。每项测试的日志写入 `out/s4_sim/<用例名>/result.log`，重跑时用 `--work DIR` 指定新目录。

| 单项 | 测试台与覆盖内容 |
|---|---|
| [`fsm`](sim/fsm.sv) | 直接从 [`d8_c2h.sv`](src/utility/d8_c2h.sv) 提取 `d8_marker` 状态机，将看门狗缩为 4 位（16 拍），覆盖同拍 `QSTS` 应答、延迟应答、无关 `opcode`、过早/重复应答、16 位包序号回卷及四个等待阶段的超时锁存；**无需先跑综合**。 |
| [`ports`](sim/tb.sv) | 两个端点各自在 CMAC 侧自环回。独立拉低反压卡住普通完成项、marker 数据拍和 marker 完成项，核查 `STOP` 不会提前放行，并注入 `qid`、`port_id`、`token`、状态位错配及迟到正确应答等负例。 |
| [`wire`](sim/wire.sv) | 两套真实包适配与端点 RTL 运行在独立异步时钟下，在 CMAC 接口通过单拍存转链路交叉互连。每个方向发送 `255` 帧 64 字节报文后注入 `ID = 256` 的 marker，并故意错开两侧 `QSTS` 应答时刻。 |

注意区分公开测试台与实验室联仿：本仓库的公开仿真用 Python（[`sim/run.py`](sim/run.py)）生成测试帧，并逐帧比对对端收到的 512 位载荷以及 QDMA 插入颜色位之前的原始完成项；实验室早先联仿用过的 Windows C 编解码程序及实验驱动均未随仓打包。在这三项 XSim 仿真里，QDMA 硬核、`QSTS` 接口和外部光路均由仿真模型替代，因此仿真用于验证流控与排空握手逻辑，不测量物理 PCIe 主机内存 DMA 或光口线速吞吐。本目录源码延续对应上游与项目模块的 [`Apache-2.0`](../LICENSES/Apache-2.0.txt) / [`CERN-OHL-S-2.0`](../LICENSES/CERN-OHL-S-2.0.txt) 许可归属，详见 [`../NOTICE.md`](../NOTICE.md)。
