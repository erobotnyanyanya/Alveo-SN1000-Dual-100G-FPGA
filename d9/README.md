# D9 Packet Fabric · 开发中

这里只发布 SW9 离线实验。已从公开输入重新生成工程，核对了三个 QDMA 和两个 CMAC 的模型及组件参数。完整布线结果来自原始 SW9 构建。

[English](README_EN.md) · [D8S4 实卡基线](../d8s4/) · [实验日志](../docs/development/#d9-switch) · [来源和许可](../NOTICE.md)

SW9 把[帧交换逻辑](src/utility/d9_switch.sv)放到 CMAC1 时钟域。默认仍是两个主机端点各接一个 100G 口。两个主机 QDMA 各一个 PF，板内 Arm QDMA 两个 PF。三份 IP 的能力上限都是 Gen4 x8。主机与板内实际协商速率要分别测。当前[互锁](src/n6_board.sv)要求主机路径停用才能做独立交换实验。主机收包同时镜像到 Arm、DDR 溢出和主机 PF1 管理均未集成。

## 从源码建立工程

使用 Python 3.11+、Vivado 2026.2、XCU26 器件支持与所需 IP 许可。以下命令从仓库根目录运行。路径尽量短，只用 ASCII，避开空格。默认按 [D8 的上游版本](../NOTICE.md)取得两个外部文件，也可以在第一条命令追加 `--upstream D:/onic` 使用离线副本。

~~~powershell
python -B d9/build.py D:/pf --until project
python -B d9/build.py D:/pf --start synth --until route
python -B d9/build.py D:/pf --start audit
python -B d9/build.py D:/pf --start review --until review
~~~

构建脚本从 D8S4 的 100 个输入中去掉旧 Arm 模块，替换 7 个文件，增加 6 个文件，按[增量清单](overlay.json)和继承的哈希校验 105 个输入。完整清单生成在 `D:/pf/sw9/manifest.json`。不需要已有 DCP。只重建源码可用 `--until prepare`，脚本自测用 `python -B d9/test_build.py`。

## 怎样判断结果

原始 SW9 运行在 Vivado 2026.2，重新打开 `routed.dcp` 后仍有 552,600 条网络全部布通，WNS +0.013 ns，WHS +0.010 ns，WPWS 0.000 ns，最小总线偏斜余量 +0.852 ns。这个单次结果不能预测其他布局。此处没有上板结果。

最后的 `review` 独立检查原报告、重开报告、DCP 哈希与遗留问题。原始运行在此步骤会返回 **2**。保留两条 CMAC0 物理约束覆盖告警、一个无匹配实例的 AXI-Lite 时钟转换器约束、三个 TIMING-7、14 个 CDC-10 和 6 个 CDC-11 目标，以及 5 个输入和 1 个输出延迟待核查。包括 Arm 收发两侧的复位分发。流程止于报告，不导出位流。

## 小包实验

[XSim 测试台](bench/perf_tb.sv)在单个真实主机端点的两侧接理想 QDMA 握手模型和 CMAC 激励。它包含缓存、跨时钟 FIFO 和 C2H ECC。PCIe 事务、硬核调度、D9 交换路径及 Windows 软件都不在仿真范围内。完成上述综合后在 Windows 上运行，`--bin` 指向 Vivado 的 bin 目录。

~~~powershell
python -B d9/bench/run.py D:/pf/sw9 --bin C:/AMDDesignTools/2026.2/Vivado/bin --out D:/pf/sim
~~~

也可将第一个参数换成已综合的 D8S4 `p13` 目录。原始计数见 [P13](bench/p13.txt) 和 [SW9](bench/sw9.txt)。表中 L 按 AXIS 字节数计，已去掉 FCS。计入 FCS、前导码和平均帧间隔后，单口需求为 `12500 / (L + 24)` Mpps。端点的零空拍上限为 `250 / ceil(L / 64)` Mpps。

| L | 需要的 Mpps | 输入帧 | 接收完成 | 丢帧 | 峰值 RAM 拍数 |
|---:|---:|---:|---:|---:|---:|
|65|140.449|4,096|3,902|194|512|
|75|126.263|30,000|29,957|43|512|
|76|125.000|4,096|4,096|0|2|

两版相同。65–75 B 的两拍开销使单口理论线速上限落在 89–99 Gb/s。有限突发从空缓冲开始，最后允许排空，表中比例不能外推为长期丢包率。60 B 对应含 FCS 的最小 64 B 线帧，C2H 可收。当前 H2C 只允许 64–1518 B，60 B 会触发端点故障。测试台专门检查了这一行为。
