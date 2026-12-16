# D8S4 · 双端点 C2H 队列排空

[English →](README_EN.md) · [开发日志](../docs/development/) · [D8S3](../d8s3/)

最后一帧进了 QDMA，完成项可能还堵在后面。这时候回 STOP 成功，主机就可能提前收掉接收队列。D8S4 给每个端点加了一套独立的排空控制器。即使两边都用 QID 0，也各等各的回包。

1. [端点](src/utility/d8_endpoint.sv)等普通数据和完成项排空，再向 C2H 申请发一个 marker。
2. [C2H 通路](src/utility/d8_c2h.sv)用一拍送出 64 字节的 marker。完成项 FIFO 从 43 位扩到 44 位，多出来的一位把 marker 和普通帧分开。
3. [QDMA 封装](src/utility/d8_qdma.sv)把 QSTS 接回控制器。marker 的完成项握手后，最早同拍就能收到应答。队列号、端口、标识或状态不对，或者等到超时，这次 STOP 都会失败。迟到的正确回包也不能把失败改成成功。

实验工程已完成综合和 `link_design`，优化前网表里能看到两套控制器和两个 PF0。最终布线、时序和实卡 DMA 结果待测。上板前先看 [VCCINT 排障记录](../docs/bring-up/)，确认核心电压稳定在 0.85 V。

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
