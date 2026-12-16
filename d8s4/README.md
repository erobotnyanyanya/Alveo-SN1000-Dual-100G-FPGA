# D8S4 · 双端点 C2H 队列排空

[English →](README_EN.md) · [开发日志](../docs/development/) · [D8S3](../d8s3/)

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

主机回收队列前，仍要检查 QDMA 队列错误状态和写回环的归属。

D8S4 实验工程已完成离线构建。[重开检查点复核](../docs/development/#d8s4-route)，全设计建立余量为 19 ps，保持余量只有 1 ps。QDMA 路径已通过复核，原有的 18 个 Critical CDC 目标仍在。[升级前的 D8S3 空闲链路检查](../docs/development/#d8s4-preflight)已完成。

D8S4 已写入 FPGA 配置 Flash，[独立读回的 40 MiB](../docs/development/#d8s4-flash) 与预期逐字节一致。[关机再上电后](../docs/development/#d8s4-boot)，D8S4 自动加载，两路 PCIe 均协商到 Gen3 x8。双口空闲观察 60 秒未新增错误，QSFP1 不可纠正码字累计值保持在 3。换驱动前出现过一次 `0x50` 蓝屏，原因未明。

两个端点先用 UMDF 0.8.5.0 通过了 [BAR0 和 BAR2 读回检查](../docs/development/#d8s4-umdf)，随后都加载了 [KMDF 0.9.4](../docs/development/#d8s4-kmdf)。CPU 在两端缓冲区之间各复制一帧 64 字节的数据，内容校验和资源释放均通过。这轮没启用 FPGA DMA。

换用 KMDF 0.9.5 后，[硬件 DMA 双向各传一帧](../docs/development/#d8s4-first-dma)，每帧 64 字节都与对端发送内容一致。PORT0 在 ACK 前检查完成上下文时发现 W4 不符，未记录实际值。测试停止，两端保留映射，ACK、marker 排空和资源释放均未完成。主机吞吐待测。

[重启后两轮空闲观察](../docs/development/#d8s4-idle-recheck)均无新增错误。QSFP1 首样已有失锁记录、4,009 个已纠正码字和 15 个不可纠正码字，仍需复查。主机数据通道已关闭，未重试 DMA。

换用 [KMDF 0.9.6.0](../docs/development/#d8s4-cq-ack) 后，双向各一帧 64 字节校验通过，两端的 CQ ACK 和 STOP marker 检查也都通过了。PORT0 的 C2H 状态字仍为 `0x300`，尚未确认排空，两端映射都保留着。持续吞吐待测。

[KMDF 0.9.6.1 复测](../docs/development/#d8s4-rx-w1)时，双向各一帧 64 字节校验通过，两端 CQ ACK 和 STOP marker 检查也都通过了。停队后两端 TX 状态和 credit 计数归零，PORT0 的 RX W1 仍为 `0x300`，PORT1 尚未完成最后一步检查。排空未确认，两端映射都保留着。持续吞吐待测。

[KMDF 0.9.6.2 离线实验](../docs/development/#d8s4-255-model)把每个方向的帧数固定为 255，发第一帧前先采一次 RX 状态。

[KMDF 0.9.6.2 实卡测试](../docs/development/#d8s4-255-hardware)时，两路 PCIe 都跑在 Gen3 x8。双向各发一批 255 帧，每帧 64 字节，510 帧和对应的完成项全部校验通过。两端 CQ ACK 都到了 255，STOP marker 检查也都通过了。停队后首个端点的 RX W1 仍为 `0x300`，排空尚未确认，持续吞吐还没测。

[KMDF 0.9.6.3 离线回归](../docs/development/#d8s4-staged-go)已通过。每端在同一轮 `GO` 内累计发到 1、32、128、255 帧时分别校验。

[KMDF 0.9.6.3 实卡分段测试](../docs/development/#d8s4-staged-board)在双 Gen3 x8 上每方向各传 255 帧，510 个载荷和对应完成项全部匹配。两端 ACK 和 STOP marker 均通过。首帧时 RX W1 从 `0x200` 变为 `0x300`，最后仍为 `0x300`。排空未确认，队列环回绕和持续吞吐待测。

[KMDF 0.9.6.4 候选版](../docs/development/#d8s4-rx-writeback)调整了接收写回和末项检查，已通过离线测试。

[KMDF 0.9.6.5 实卡测试](../docs/development/#d8s4-prefetch-board)在双 Gen3 x8 上双向各传 255 帧，每帧 64 字节。510 帧校验和两端 CQ ACK、STOP 均通过。关闭低延迟预取后三项计数对齐，RX W1 仍为 `0x300`。排空未确认，两端 DMA 缓冲区都保留了，持续吞吐待测。

0.9.6.6 已通过离线模型测试，尚未上机。

上板前先看 [VCCINT 排障记录](../docs/bring-up/)，确认核心电压稳定在 0.85 V。

## 编译

在仓库根目录执行。参考环境为 Python 3.10+、Vivado 2026.2，安装 XCU26 器件支持并准备好 QDMA 5.1 和 CMAC UltraScale+ 3.1 生成 bit 所需的许可。加载 Vivado 环境，输出目录用短英文路径，别带空格。

~~~sh
python -B d8s4/build.py out
~~~

[构建脚本](build.py)从 D8 取基础文件，沿用 D8S3 的顶层、板管和两份 CMAC 文件，再套用[本版的五个改动](overlay.json)。首次运行会拉取[两个固定版本的上游文件](../NOTICE.md)。离线可加 `--upstream out/p9` 指向准备好的 D8 源码树。无需旧工程的 DCP。生成的 `n6_44385334_lab.bit` 和同名 `.ltx` 在 `out/p13/r4/`，脚本不连接硬件。

要在综合后先跑仿真，改用下面这组命令，从新目录开始。

~~~sh
python -B d8s4/build.py out --until synth
python -B d8s4/sim/run.py all
python -B d8s4/build.py out --start route --until check
python -B d8s4/build.py out --start bit
~~~

[实现脚本](flow/link.tcl)在新进程链接网表，检查两套 marker 控制器，再做优化、布局和布线。`placed.rpt` 给的是布局估计。最终看 `timing.rpt`、`route_status.rpt`、`cdc_details.rpt` 和 `methodology_recheck.tsv`。[导出前检查](validate.py)会重开布线检查点复核 QDMA 时序。已有的 CDC 和 TIMING-7 仍要人工看。

## 仿真

只用 Python 检查仓库内的源码哈希、测试向量和构建流程，可运行以下两条命令。第二条用模拟工具调用测试断点续跑和异常退出。

~~~sh
python -B d8s4/sim/run.py check
python -B d8s4/test_build.py
~~~

[XSim 入口](sim/run.py)的 `all` 也可以换成下表中的单项。默认取 `out/p13` 下的本地 IP 产物。换了构建目录就传 `--build 目录`，重跑用 `--work 新目录`，每项的日志在对应子目录的 `result.log`。

| 单项 | 检查内容 |
|---|---|
| [fsm](sim/fsm.sv) | 直接从 RTL 提取状态机。单测把看门狗缩到 4 位，覆盖同拍应答、延迟、重复应答、ID 回卷和四个阶段的超时。无需先综合。 |
| [ports](sim/tb.sv) | 两个端点各自环回。分别卡住普通完成项、marker 数据和 marker 完成项，检查 STOP 会不会提前返回，再注入错误应答。 |
| [wire](sim/wire.sv) | 两套包适配 RTL 异步运行，CMAC 侧交叉连接。每向 255 帧，每帧 64 字节，最后两边的 marker ID 都应为 256，回包故意错开。 |

公开版用 Python 生成测试帧，逐帧比对对端收到的数据和 QDMA 加颜色位之前的完成项。实验室用过的 Windows C 代码和驱动没有打包。QDMA、QSTS 和光路由仿真模型提供，仿真不测主机内存 DMA 或光口吞吐。
