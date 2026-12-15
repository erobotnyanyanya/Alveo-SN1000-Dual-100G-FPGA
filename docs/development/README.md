# 从两个光口到两条主机通路
## Bringing up both ports on the Alveo SN1000

[返回项目首页 / Project home](../../README.md) · [English](#english) · [测试记录 / Test records](../../d8/results/)

## 中文

### 起点：2022 年的数据表为何只列出 Port 1 的单口配置？

当时翻到的 [Xilinx DS989 v1.4（2022 年 4 月 22 日）](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=1)有个耐人寻味的细节。第一页说这张卡有两个 QSFP28 接口，紧接着写明当时只支持通过 Port 1 的单路 100GbE 配置。翻到[第二页表 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2)，两种 SN1022 型号的名称旁又都标着 2×100G。

这两条信息在 2022 年就同时出现了。[AMD 产品页](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html)上的 2×100G QSFP28 也只说明接口规格。要确认官方固件是否支持双口同时满载，还需要明确的配置说明。我想验证的是另一个问题：自己开发 FPGA 数据通路，能不能把这张卡的两个光口同时跑到 100 Gb/s？为此，我让两个口互为对端，给每一帧编上序号，再把两边的收发计数对起来。

2026 年 11 月 10 日整理公开资料时，能找到双口设计、可生成的工程和不同条件下的上板记录。那一轮调研中，始终缺少一份把几件事放在一起的记录：**哪一版设计、两口如何连接、两个方向重叠跑了多久、每端发出多少帧、对面究竟收对多少帧。** 这也是这个项目想补上的内容。

还有一个更实际的目标。要把这张卡用作 Windows 主机上的双口网卡，遇到“收不到包”时，至少要能回答三个问题。光模块和链路准备好了吗？帧是否正确穿过 FPGA？主机有没有交出描述符，并收到对应的完成项？如果第一次测试就依赖所有环节，任何一处出错，最后看到的可能都只是接收计数为零。

因此开发分成两条可以独立验证的路径。先让 FPGA 自己发包、验包，这样没有 Windows 驱动也能测光路。再把两个端口分别接到主机，先读状态，接着验证单帧，最后才测持续吞吐。即使主机功能还在开发中，这张卡也可以用来做双向以太网实验。

### 11 月：先弄清楚两个口的区别

调研时在不同项目里会遇到 SN1000、SN1022、U45N 和 au45n 等名称。真正开始移植时，最有用的比较单位是每条通路用到了什么资源。固定版本的 Taxi AU45N 示例启用了 GTY 那一路，另一路使用 GTM。两者的收发器原语、复位和校准过程不同，复制一个 GTY 实例无法补齐第二个端口。项目参考 OpenNIC Shell 的双 CMAC 组织方式，分别处理两侧的收发器和时钟。

早期[整帧转发器](../../optics/rtl/sn1000_forward_path.sv)先收完整帧，再决定是否转发。代价是增加缓存和延迟，好处是遇到末拍报错、半帧复位或缓存饱和时，可以直接验证对端有没有收到半截数据。[测试平台](../../optics/tb/tb_forward.sv)覆盖了 60、64、65、100、1514、9214 字节等长度。64 和 65 字节正好跨过 512 位接口一拍的边界。这些是早期转发器的仿真用例，D8 主机通路仍按 64–1518 字节配置。

调试接口也影响了实验顺序。11 月 15 日整理了 [SmartLynq 双层转接板](../../hardware/adk2-2l/)的制板文件，这一版只做过静态检查。11 月 24 日的一次外部直连尝试停在 JTAG 扫描，未能加载待测设计。那轮的收发帧数只能记为“未测”。把它写成零丢包或者光口失败，都会误导后续排查。

### 12 月 12–13 日：先查清楚 0.72 V 和 0.85 V

在 Windows 里看到设备后，我发现核心电压只有约 0.72 V。之后板管的 501 帧有效回包与 FPGA SysMon 读数吻合。一次整卡重启后读数回到约 0.85 V，原因仍待定位。两次启动的结果让我把上电电压检查放到了光测之前。[开发踩坑记](../bring-up/)整理了失败的对照和未执行的板管维护方案。

### 12 月 13 日：从不锁定，到帧全对却仍有误码

**先缩小问题范围。** OPT2 的 PMA 内回环能够通过，接上 OM4 后却没有取得块锁定。测试中分别检查了模块管理状态、低功耗请求、端口对应关系和 RS-FEC 设置。还用不同的闪灯节奏核对挡板，确认逻辑口 0 对应 QSFP2，逻辑口 1 对应 QSFP1。后面的统计都按挡板标记报告，避免替换错方向的模块。

**再看整条光路。** 在 OPT4 阶段，重新插紧 QSFP1 侧光纤后，双向外部回环通过。此时 QSFP2 的接收纠错计数仍持续增长。OPT5 加入分路统计，才看到错误集中在 QSFP2 接收 CH2。下表摘自当时的两个窗口，均为窗口内增量。

| 观察窗口 | CH2 错误符号 | 纠正码字 | 新增不可纠正码字 |
|---|---:|---:|---:|
| 空闲 30.006 秒 | 1,988,864 | 1,979,485 | 0 |
| 8 轮短帧，含帧间空闲，共 30.245 秒 | 2,003,244 | 1,993,713 | 0 |

第二个窗口里，每个方向都是 **2,048 帧发出、2,048 帧内容正确**，两边的 FCS 错误增量也都是零。FEC 已经在数据交给 MAC 之前修复了错误。只看应用收到的内容，会错过这条链路当时对纠错的依赖。

**最后做替换对照。** 两个笼位分别做电回环，都未复现持续误码。换 OM4 并重新插装模块后，纠正量下降但仍非零。随后换掉对端 QSFP1 的发射模块，QSFP2 接收 CH2 的空闲纠正量从每秒约 30,148 个码字降至零。与此同时，该通道报告的收光功率反而从 905 降至 758 µW。单看功率大小无法预测这一轮的误码。没有换回原件复现，模块本身与重新插接的影响仍无法区分。

### 为什么半小时通过后还要改 RTL？

当晚 OPT6 每方向发送 27.5 亿帧，持续 1,807.520 秒，364 组采样未发现新增的错误符号、FEC 纠正、不可纠正码字、FCS 或内容错误。接下来希望连续满载一小时。硬件发生器达到目标帧数会自行停发，延长 Tcl 的观察时间只会多采一段空闲期。连续跑两轮则有停发、排空和重启的空档。

以每帧 8192 字节 AXI 数据，加上前导码、FCS 和帧间隔共 8216 字节估算：

~~~text
100,000,000,000 × 3,600 / (8,216 × 8) ≈ 5,477,117,819 帧 / 方向
32 位无符号计数器最大值                 = 4,294,967,295
~~~

OPT7 将序号和主要帧计数扩为 33 位，序号最高位也写进首拍。否则只扩大发送总数，接收端看到的帧身份仍可能在中途重复。D8 采用这套[发包与内容校验逻辑](../../d8/p9/src/sn1000_optical_test.sv)，目标设为每方向 55 亿帧。

这个变化可以直接在[归档计数](../../d8/results/counters.txt)里检验。最后一组 i=724 中，RATE 的 good 为 5,500,000,000，FEC5 中 MAC 的 32 位 good 为 1,205,032,704。两者正好相差 2³²。看到较小的数值时，先确认读取的是哪个计数器、位宽是多少，再判断有没有丢帧。

### 12 月 14 日：分别观察两个接收端

[EYE2 八路接收图](eye2/receivers.png)记录了同一次 OM4 直连测试。GTY 扫描相位与电压偏移，GTM 记录均衡后电平。两者的横轴含义不同。此时发包器空闲，满载时的帧完整性由后续 D8 长测验证。

### 12 月 14 日：为什么从双 PF 改成双 x8？

C1 至 C3 先处理复位和时钟。C1 用组合信号驱动 CMAC 复位同步器，C2 增加 125 MHz 寄存器，C3 让 CMAC 先释放，外围逻辑再等八个周期并经过四级同步器。另一条跨时钟复位由单周期脉冲改为[请求与应答](../../c3/n6_arm_reset.sv)。这样可以区分“源端已经发出请求”和“另一时钟域确实收到了请求”。C3 的结论止于离线实现。

早期设计让两个物理功能共用主机侧 QDMA 和 PCIe Gen3 x16。按每条通道 8 GT/s 和 128b/130b 编码计算，单方向上限为 8 × 16 × 128/130 ≈ 126 Gb/s，还要扣除事务和 DMA 开销。一口发、一口收会分别占用 PCIe 两个方向，而两口同时向主机接收需要在同一方向承载约 200 Gb/s。前一种测试无法回答后一种负载能否跑满。

原厂还列出单路 Gen4 x8，单向带宽上限与 Gen3 x16 相同。我想到把插槽的两组 lane 各接一个 PCIe 硬核，给每个口一条独立链路。这个想法后来在 [D8 双 Gen4 x8 方案](../pcie/)中实现。

C4 把端口选择、队列归属和启停顺序明确下来。发出 STOP 后还要等已接收的数据排空。D8 进一步将两个端口拆成独立的[主机端点](../../d8/p9/src/utility/d8_endpoint.sv)，每端各有 PF0、队列 0 和自己的时钟域。两个端点都以 Gen4 x8 为目标。达到 Gen4 时每路的编码后上限约 126 Gb/s。若仍协商到 Gen3，每路约 63 Gb/s，拆分本身不会提高总带宽。

主机现在可以分别观察两路的进度，但共享插槽复位仍会同时影响两端。[双端点仿真](../../d8/sim/tb.sv)覆盖了停止、单端重启、背压和错误长度。405 次模拟 BAR2 读取还包含刻意跨越更新时刻的快照，检查软件能否拒绝前后不一致的数据。QDMA 硬核以接口模型代替，真实 DMA 仍待上机验证。

### 12 月 15 日：选择 R4，给一小时做最终对账

P9 保留了两套布线结果。R4 的建立和保持余量分别为 +0.023 / +0.004 ns，R5 为 +0.004 / +0.009 ns。两者各有优势，最终选择建立余量较大的 R4 做实测。对 388 条 TIMING-16 提示按原始起终点和时钟重新检查，保留原约束。[实现摘要](../../d8/results/implementation.txt)仍列出 18 项需要审查的 Critical CDC。

在独立底板上，两个光口各安装一只 Finisar FTLC9559REPM，用一根康宁（Corning）OM4 12 芯 MPO 跳线直连，主机数据路径关闭。各方向发送 3615.040 秒。因为 JTAG 顺序读取不同端口，不能把中途两个瞬时计数直接相减来算丢包。测试用 725 组采样确认双向重叠满载至少 3604.983 秒，停发并排空后再交叉核对两端。每方向 55 亿帧全部通过，错误符号、FEC 纠正、不可纠正码字、FCS 和内容错误均为零。

[长测结果](../../d8/results/endurance_verified.txt)对应固化前的运行。随后另做 Flash 回读、启动和每方向 16,384 帧的短测。早期收发器测试的累计误码、这次以太网长测的窗口增量和固化后的短测属于不同实验，不能合并成一个“全部零误码”的结论。

### 12 月 16 日：同一份 D8，换了启动条件

Windows 上的只读检查确认 [两个端点均为 Gen3 x8](../../d8/results/host-links.txt)。65:00.0 对应 QSFP1，66:00.0 对应 QSFP2，这是该主机当次枚举的结果。同时，[30 秒光口记录](../../d8/results/host-optics.txt)显示两边 MAC 时钟都在约 322.266 MHz，PCS 块锁定、FEC 对齐和码字却一直没有出现。

回看前一天，长测前模块已收到退出低功耗的请求，切换 FPGA 设计时整卡仍有供电。换到主机后，启动顺序和模块管理状态不再有相同保证。时钟存在、配置完成、PCIe 枚举和光口锁定因此要分别记录。现有证据还不能把原因定为某个引脚、模块或驱动。

### 12 月 16 日 · D8S1 把低功耗请求读了出来

我在 FPGA 里加入只读板管查询窗口，保留了两条主机通路。写入 FPGA 配置 Flash 后，独立回读的 40 MiB 全部符合预期。关机约 30 秒再开机，市电仍接通，JTAG 读到新版标识 0x44385331。两个端点都协商到 Gen3 x8，Windows 只读驱动均为 Code 0。

[七笔板管回复](../../d8s1/)显示两只模块在位、供电使能、复位释放，LPMode 却都为高。约 30 秒里，两口均未锁定，也没有收到 FEC 码字。低功耗请求与失锁同时出现，但模块内部覆盖位、实际功耗和光功率尚未测量。诊断版也改变了板管握手。下一步是用 D8S2 对比解除低功耗请求前后的模块状态和光口计数。

## English

### Why did the 2022 data sheet list support for Port 1 only?

The first page of [Xilinx DS989 v1.4, dated 22 April 2022](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=1), describes two QSFP28 connections and then limits the supported 100GbE configuration to Port 1. On the next page, [Table 1](https://docs.amd.com/api/khub/documents/rllO00cN~P_4HGlYrQWB6w/content#page=2) labels both SN1022 SKUs as 2×100G.

Both statements appeared in the same 2022 document. The 2×100G QSFP28 entry on [AMD’s product page](https://www.amd.com/en/products/accelerators/alveo/sn1000/a-sn1022-p4.html) describes the interfaces. It does not establish whether AMD firmware supports simultaneous line rate on both ports. I set out to see whether my own FPGA datapath could sustain 100 Gb/s on each port at the same time. I connected the ports to each other, numbered the frames and compared each transmitter’s count with the opposite receiver’s verified total.

The initial research on 10 November 2026 turned up dual-port designs, buildable projects and hardware reports from different setups. What remained hard to find in that survey was a single account tying together the design revision, cabling, time under simultaneous load, transmitted frame counts and the number of frames verified at each receiver. This project aims to make that experiment reproducible.

There is a practical reason for separating the tests. The longer-term goal is to use both ports from Windows. If a receive queue stays empty, did the optical link come up? Did a valid frame make it through the FPGA? Did the host supply a descriptor and get a completion? A zero in the receive counter looks the same in all three cases.

That led to two paths that can be exercised separately. An FPGA generator and checker make optical tests possible before a host driver exists. The host path can then be brought up in steps, starting with read-only status, followed by one frame and its completion, then sustained traffic. The standalone path remains useful for Ethernet experiments while host support evolves.

### November · Two cages, two transceiver designs

The same research trail led through SN1000, SN1022, U45N and au45n. To port the design, I compared the hardware resources that each example actually instantiated. The pinned Taxi AU45N example enabled the GTY side. The second port uses GTM, with different primitives, reset behavior and calibration. The project drew on the dual-CMAC organization in OpenNIC Shell and treated the two transceiver and clock paths separately.

The early [store-and-forward design](../../optics/rtl/sn1000_forward_path.sv) waits for an entire frame before releasing it. This costs buffering and latency, but makes the failure cases easy to observe. If the final beat reports an error, reset arrives mid-frame or the FIFO fills, does a partial frame escape? The [testbench](../../optics/tb/tb_forward.sv) uses lengths including 60, 64, 65, 100, 1514 and 9214 bytes. A 64-byte frame fits one 512-bit beat, while 65 bytes requires a second beat. These sizes describe the early simulation. D8's host path is configured for 64–1518 bytes.

Debug access shaped the schedule too. The [two-layer SmartLynq adapter](../../hardware/adk2-2l/) fabrication set dates to 15 November and has static checks only. One direct-connect attempt on 24 November stopped at the JTAG scan before the test image could load. Both frame counts were recorded as unmeasured. That run established nothing about packet loss or optical link quality.

### 12–13 December · Two voltage levels on one card

Windows could see the endpoints while the core rail was near 0.72 V. Later, 501 valid controller replies agreed with SysMon. The rail returned to about 0.85 V after one card restart. The cause remains open. I now check the rail before optical tests. The [bring-up notes](../bring-up/#english) include failed controls and the untried controller maintenance plan.

### 13 December · Every frame arrived, but one lane needed constant correction

OPT2 passed internal PMA loopback. The external OM4 connection still failed to achieve block lock. The investigation covered module management, low-power requests, front-panel identification and RS-FEC settings. Distinct LED patterns confirmed that logical port 0 was QSFP2 and logical port 1 was QSFP1. Subsequent replacement tests used the front-panel labels.

Reseating the fiber at QSFP1 during OPT4 brought up the external link in both directions. The corrected-codeword count at QSFP2 continued to climb. OPT5 separated the lane counters and localized the symbol errors to receive channel CH2 at QSFP2. These are increments from two observation windows.

| Window | CH2 symbol errors | Corrected codewords | New uncorrectable codewords |
|---|---:|---:|---:|
| Idle, 30.006 s | 1,988,864 | 1,979,485 | 0 |
| Eight short bursts including idle gaps, 30.245 s | 2,003,244 | 1,993,713 | 0 |

In the second window **all 2,048 frames in each direction passed the content check**, with zero new FCS errors on either port. FEC had already repaired errors before the MAC received the frames. A payload-only test would have missed how much correction the link needed.

Electrical loopback at each cage failed to reproduce the persistent errors. Changing the OM4 cable and reseating the modules reduced the correction rate but left it above zero. After replacing the transmitting module at QSFP1, the idle correction rate at QSFP2 CH2 fell from about 30,148 codewords per second to zero. Reported receive power on that channel actually fell from 905 to 758 µW. The original part was never reinstalled to reproduce the fault, so the module and the effect of reseating remain competing explanations.

### Why a longer test needed an RTL change

That evening OPT6 sent 2.75 billion frames per direction in 1,807.520 seconds. Across 364 samples, symbol errors, corrected and uncorrectable codewords, FCS errors and payload errors showed no increase. The next goal was an uninterrupted hour. The generator stopped by itself at its frame target. Extending the Tcl observation period would have recorded idle time. Running twice would have introduced a drain and restart gap.

Using 8192 AXI bytes per frame and 8216 bytes on the wire including overhead, an hour at 100 Gb/s requires approximately 5,477,117,819 frames per direction. A 32-bit unsigned counter tops out at 4,294,967,295.

OPT7 widened the sequence number and main frame counters to 33 bits. The extra sequence bit travels in the first beat so the receiver can distinguish frames after the original sequence space wraps. D8 carries this [generator and checker](../../d8/p9/src/sn1000_optical_test.sv) forward with a target of 5.5 billion frames per direction.

The last sample in the [archived counters](../../d8/results/counters.txt) illustrates the issue. At i=724, RATE reports 5,500,000,000 good frames, while the 32-bit MAC good counter in FEC5 reports 1,205,032,704. The difference is exactly 2³². Checking counter width and provenance explains the apparent discrepancy.

### 14 December · Inspecting both receivers

The [eight EYE2 receiver plots](eye2/receivers.png) come from one OM4 session with the generator idle. GTY sweeps phase and voltage offsets. GTM records post-equalization levels by sample index. The subsequent D8 endurance run tested frame integrity under sustained load.

### 14 December · Why move from two PFs to two x8 endpoints?

C1 through C3 tackled clocks and resets first. C1 drove the CMAC reset synchronizer from combinational logic. C2 added a 125 MHz register. C3 released the CMAC first, waited eight more cycles and passed the wrapper reset through four synchronization stages. A second reset crossing changed from a one-cycle pulse to a [request and acknowledgement](../../c3/n6_arm_reset.sv), making receipt in the other clock domain observable. C3 reached offline implementation.

The early design put both physical functions on one host QDMA and a Gen3 x16 link. After line coding, that is roughly 8 × 16 × 128/130 ≈ 126 Gb/s per direction, before transaction and DMA overhead. Sending on one port while receiving on the other uses opposite PCIe directions. Receiving at 100 Gb/s on both ports demands about 200 Gb/s in the same direction. A successful test of the former cannot establish the latter.

The other factory option, a single Gen4 x8 link, has the same one-way ceiling as Gen3 x16. My idea was to use both groups of eight lanes with separate PCIe blocks, one per optical port. That became the [D8 dual Gen4 x8 design](../pcie/#english).

C4 made queue ownership, port selection and start/stop ordering explicit. A stop request has to allow accepted data to drain. D8 then gave each port its own [host endpoint](../../d8/p9/src/utility/d8_endpoint.sv), PF0, queue 0 and clock domain. Each targets Gen4 x8, about 126 Gb/s after line coding. At Gen3 each x8 link has about 63 Gb/s. Splitting the slot alone does not increase aggregate bandwidth.

Both endpoints still share the physical slot reset. The [dual-endpoint simulation](../../d8/sim/tb.sv) exercises stop, independent restart, backpressure and invalid lengths. Its 405 simulated BAR2 reads include snapshots deliberately spanning updates, so the reader must reject inconsistent data. QDMA is modeled at the interface. Physical DMA remains a separate test.

### 15 December · Choosing R4 and accounting for an hour of traffic

P9 retained two routed implementations. R4 had +0.023 ns setup and +0.004 ns hold slack. R5 had +0.004 ns setup and +0.009 ns hold slack. R4 went to hardware for its larger setup margin. A separate review revisited 388 TIMING-16 warnings using the original endpoints and clocks without changing constraints. The [implementation summary](../../d8/results/implementation.txt) still lists 18 Critical CDC findings requiring review.

On the standalone carrier, a Corning OM4 12-fiber MPO patch cable linked two Finisar FTLC9559REPM transceivers on the same SN1000. The host paths were disabled. Each direction transmitted for 3615.040 seconds. JTAG read the ports sequentially, so subtracting two live counts could mistake sampling delay for loss. The 725 samples established at least 3604.983 seconds of simultaneous full load. After transmission stopped and the paths drained, each sender's total matched 5.5 billion verified frames at the peer. Symbol errors, corrected and uncorrectable codewords, FCS errors and content errors were all zero in this window.

The [endurance run](../../d8/results/endurance_verified.txt) preceded Flash programming. Independent readback, boot and a 16,384-frame test in each direction followed. Earlier transceiver error totals, Ethernet counter increments in this hour and the post-boot smoke test cover different intervals and measurement layers.

### 16 December · Same D8 image, different startup conditions

Read-only checks on Windows found [two Gen3 x8 endpoints](../../d8/results/host-links.txt). In that enumeration, 65:00.0 mapped to QSFP1 and 66:00.0 to QSFP2. During a [30-second observation](../../d8/results/host-optics.txt), both MAC clocks ran near 322.266 MHz, yet neither port showed PCS block lock, FEC alignment or incoming codewords.

Before the endurance run the modules had received requests to leave low-power mode. The card stayed powered through an FPGA image change. The host setup did not establish that same startup sequence or module state. Clock presence, FPGA configuration, PCIe enumeration and optical lock therefore need separate observations. These results do not isolate the cause to a particular signal, module or driver.

### 16 December · D8S1 exposes the low-power requests

I kept both host paths and added a read-only controller query window in the FPGA. An independent 40 MiB readback matched the expected Flash contents. After about 30 seconds off with AC connected, the host booted and JTAG reported 0x44385331. Both endpoints negotiated Gen3 x8 and both read-only Windows drivers reported Code 0.

[Seven verified replies](../../d8s1/#english) showed both modules present, power enabled and reset released, with LPMode asserted on both cages. Neither receiver locked or counted FEC codewords over roughly 30 seconds. Module overrides, actual power consumption and optical output remain unmeasured. The diagnostic design also changed the controller handshake. D8S2 aims to compare module state and optical counters before and after releasing the requests.
