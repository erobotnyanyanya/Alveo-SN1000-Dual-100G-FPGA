# SN1000 开发踩坑记 · Bring-up notes

[中文](#中文) · [English](#english) · [开发实录 / Diary](../development/) · [D8](../../d8/)

## 中文

### 最玄学的一次，黄灯灭了，核心电压还在 0.72 V

我最初想搞清楚一件事：同一张 SN1022 PQ，为什么上个月读到的 FPGA 核心电压 VCCINT 是 0.85 V，这次却只有 0.72 V？当时 FPGA 配置完成，Windows 也能枚举设备。如果只查这两项，很容易直接开始跑流量。

**D8 的实测工作点是 0.85 V。遇到约 0.72 V 或无法确认电压时，我会暂停加载这份实验镜像及 DMA、双口压力测试。** 0.72 V 本身有对应的器件模型。问题在于手里的设计有没有在实际工作点上通过验证。

以下是这张卡的离散观测，时间为 2026 年日本时间。表中保留了失败的对照，省略了设备标识和原始管理报文。

| 时间 | 现场情况 | 实际读数 |
|---|---|---|
| 11 月 22 日 23:10 | JTAG 读取，DONE=0 | 10 次 0.850–0.853 V |
| 12 月 12 日 22:41 | 旧 OpenNIC 设计，DONE=1 | 5 次 0.718 V，5 次 0.721 V |
| 12 月 12 日 23:10、23:18 | 主机切断交流电后重新启动，已进入 Windows | 6 次 0.71947–0.72038 V |
| 12 月 13 日 04:25 | 独立底板，SCW1 诊断 | SysMon 约 0.850 V，板管 30/30 帧报告 850 mV |
| 12 月 13 日 06:14 | 板管通信异常 | 347 帧遥测值全零，排除这段数据 |
| 12 月 13 日 13:37 → 13:56 | DS12 黄灯从亮到灭 | 起初 0.721 V，灯灭后 10 次仍为 0.721 V |
| 12 月 13 日 14:03–14:07 | 板管温度、电流和电压遥测恢复 | SysMon 0.718–0.721 V，板管 501/501 帧报告 720 mV |
| 12 月 13 日 14:36、14:40 | 整卡重启后，间隔约四分钟再次读取 | 两轮共 19 次 0.850 V，1 次 0.853 V |
| 12 月 15 日 | D8 独立双口长测 | [725 组采样](../../d8/results/endurance_verified.txt)，0.847–0.853 V |

12 月 12 日的整机断电没能恢复高档，第二天独立底板上的一次整卡重启却恢复了。两个环境不同，不能据此把重启当作修复方法。同样，独立底板上也先后出现过两个档位。那次恢复期间没有刷板管、改调压器或重写 FPGA 主 Flash。

### 哪些证据真的有用？

1. **先确认测量来源。** Windows 经 PCIe 读取和 JTAG 读取都可能来自同一个 FPGA SysMon。两条路径能互相校验软件读数，仍只算一个传感器。低档时板管另外返回了 501 帧通过校验的 720 mV，和 SysMon 吻合。全零的遥测窗口单独标为无效。
2. **把上电和加载分开。** 在高、低两次观测中，加载 SCW1 前后各自保持原档。两次板管查询的前五条请求相同，第一份有效电压回复就已经不同。把问题往上电早期追，比反复改光口 RTL 更有价值。
3. **把现象分开记。** DS12 灭、遥测恢复、VCCINT 回到高档发生在不同时间。两档下都读到了两路约 12 V 的稳态值。当前缺少从完全断电到启动完成的同步记录，无法据此还原辅助供电检测、调试板连接和板管初始化的先后关系。

### 同一份布线，换个电压模型会怎样？

我用 Vivado 2026.2 对**早期 OpenNIC 的同一个已布线检查点**做了两次离线时序复算。没有重跑布局布线，也没有在卡上切换电压。

| 器件模型 | 最差建立余量 | 建立违例端点 | 最差保持余量 | 保持违例端点 |
|---|---:|---:|---:|---:|
| -2L，0.850 V | +0.009 ns | 0 | +0.006 ns | 0 |
| -2LV，0.720 V | −1.765 ns | 22,097 | −0.174 ns | 301 |

这个对照说明沿用旧时序结论的风险。旧检查点跨 Vivado 版本重读时还有总线偏斜约束告警，因此这里只比较建立与保持。**这些违例数属于旧 OpenNIC 实验。D8 没有做过 0.72 V 下的完整签核。** D8 R4 在 0.85 V 模型下的[建立和保持余量](../../d8/results/implementation.txt)分别只有 23 ps 和 4 ps。

移植时还有一个容易忽视的差别。[AMD UG1636 的 U45N 示例](https://docs.amd.com/r/en-US/ug1636-alveo-u45n/XDC-Based-Flow)列出 -2LV，本项目的 [D8 器件配置](../../d8/p9/script/board_settings/au45n.tcl)使用 -2L。改变工程里的型号只会改变工具采用的模型，不能给卡调压。若要长期在 0.72 V 下工作，另一条开发路线是核实器件适用档位后，按对应模型重新实现并检查时序、CDC、总线偏斜与硬件行为。

### 我的排查顺序

| 观察 | 下一步 |
|---|---|
| 只有黄灯状态、DONE 或 PCIe 枚举结果 | 在加载实验设计前独立记录 VCCINT、配置状态和时间。冷启动后与进入系统后分别采样。 |
| 板管全零、读不到或与 SysMon 明显不符 | 暂停负载，先核对采样来源、报文校验和时刻。保留异常窗口，不把 0 当成实际供电。 |
| 两边都稳定在约 0.72 V | 保留现场，记录板卡版本、板管版本、主机或底板、辅助供电和调试板连接。只运行已针对该工作点验证的诊断。 |
| 重启后又回到约 0.85 V | 保留两轮间隔读数。后续用相同接线做两次独立冷启动对照，分别记录启动期和系统就绪后的读数，再决定是否恢复负载。 |
| 板管目标和实测不一致 | 先核对实际供电、反馈、故障状态和测量点。停止尝试改写电压目标。 |

下一次维护最想补的是同一时间轴上的启动记录。保持载板、供电和镜像一致，每次只改变一个条件。调试排线只在整卡断电后调整，参见 [AMD UG1538](https://docs.amd.com/r/en-US/ug1538-alveo-debug/Connecting-the-Debug-Module)。若能被动观测启动期间的电源管理总线，就可以区分板管主动选了低档、初始化跳过了设置、或者设定与输出不符。没看到事务也要先排除采样开始过晚。

### 备用方案：板管固件维护，尚未刷写

**截至这次记录，我没有给这张卡刷过板管。** D8 已写入的是 FPGA 配置 Flash。此前保存的 40 MiB 写前备份只覆盖对应的 FPGA Flash 区域，不能用来恢复板管的固件和配置。

我离线检查了两个历史 SN1022 发行包，分别对应 Gen3 x16 和单 Gen4 x8。两份 1.1.1.1021 包里的板管应用区内容相同，版本为 3.0.10.1000。早期板卡信息报文显示 3.0.5，后续 [D8S1 查询](../../d8s1/)确认完整版本为 3.0.5.1000。归档校验值只能确认下载内容与归档一致，尚未完成厂商签名和本卡适配核验。

历史代码给了三个排查方向。启动过程会参考板号和配置项，存在选择 720 mV 或 850 mV 的分支，也存在跳过设置的路径。部分查询路径可能返回推导值。**这些线索来自另一个版本。当前卡到底走了哪个分支仍未知，也没有证据表明升级就会固定到 850 mV。** [AMD PG348](https://docs.amd.com/r/en-US/pg348-cms-subsystem/Register-Space) 中的 VCCINT 瞬时值寄存器属于只读遥测。

如果低档反复出现，我会按以下顺序决定是否值得刷板管。

1. **先找匹配的维护资料。** 核对实卡料号、硬件修订、现有板管完整版本和允许的电压档位，确认厂商支持的配置读取、恢复和更新方式。优先排查配置是否丢失或启动设置被跳过。
2. **先确认能退回去。** 单独备份板管原固件、配置和板卡专属数据，确认有可用的恢复通道和匹配镜像。无法恢复时继续只读排查。
3. **查清更新范围。** 历史包的说明指向 Linux sfc 驱动配合 devlink 或 ethtool 的整包更新流程，包内还含网络管理固件、两级 FPGA 镜像和 UEFI 驱动。需要先确认是否能单独维护板管，以及整包更新会影响哪些现有设计。历史包只用于研究。
4. **提前定义验收条件。** 若以后确有适配且可回退的更新，先在相同条件下比较两次独立冷启动的电压轨迹，再检查遥测、模块状态、PCIe 枚举和短帧。最后才恢复长测。一次启动成功不足以证明问题已经解决。

### 另外几个让我改掉测试习惯的坑

- **2,048 帧全对，接收端却一直在纠错。** [OPT5 对照](../development/)中，某一路 30 秒内出现近 200 万个错误符号。现在同时看每路符号增量、纠正码字、FCS 和内容校验。
- **时钟在跑，光口仍可能完全没锁。** [Windows 上的 30 秒记录](../../d8/results/host-optics.txt)显示两路 MAC 时钟都在约 322 MHz，PCS 和 FEC 均未就绪。冷启动要同时看模块状态和物理层进度。
- **两个端点都出现了，也得看速率。** [双 x8 设计](../pcie/)在这台主机上协商成双 Gen3 x8。枚举证明了拆分成功，吞吐还要靠 DMA 实测。
- **一小时足以让 32 位帧计数回绕。** 用 [725 组计数](../../d8/results/counters.txt)交叉核对位宽、时间和收发端，排空后再对账。两个即时读数之间的差距也可能来自 JTAG 轮询时差。

## English

### The yellow LED went out. VCCINT still read 0.72 V.

The same SN1022 PQ had reported 0.85 V the previous month. Now its FPGA core rail read about 0.72 V, yet configuration completed and Windows enumerated the card. Checking only those two milestones would have made it easy to start a traffic test.

**I tested D8 at 0.85 V. If the rail reads around 0.72 V or the reading is uncertain, I hold off on loading this experimental image and running DMA or dual-port stress tests.** There is a device model for the lower voltage. The question is whether the design has been validated at the actual operating point.

These are discrete observations from one card in 2026, Japan time. Device identifiers and raw management messages have been omitted.

| Time | Setup or event | Observation |
|---|---|---|
| Nov 22, 23:10 | JTAG, DONE=0 | 10 readings at 0.850–0.853 V |
| Dec 12, 22:41 | Earlier OpenNIC image, DONE=1 | Five at 0.718 V and five at 0.721 V |
| Dec 12, 23:10 and 23:18 | Windows after removing and restoring host AC power | Six readings at 0.71947–0.72038 V |
| Dec 13, 04:25 | Standalone carrier, SCW1 diagnostic | SysMon about 0.850 V, controller reported 850 mV in 30/30 frames |
| Dec 13, 06:14 | Bad telemetry window | All-zero values in 347 frames, excluded |
| Dec 13, 13:37 to 13:56 | Yellow DS12 LED went out | 0.721 V before, ten more readings of 0.721 V afterwards |
| Dec 13, 14:03–14:07 | Temperature, current and voltage telemetry returned | SysMon 0.718–0.721 V, controller reported 720 mV in 501/501 frames |
| Dec 13, 14:36 and 14:40 | Two checks after a card restart, about four minutes apart | Nineteen readings of 0.850 V and one of 0.853 V |
| Dec 15 | D8 standalone endurance run | [725 samples](../../d8/results/endurance_verified.txt) at 0.847–0.853 V |

A host power cycle left the rail low. A later card restart on a standalone carrier coincided with a return to 0.85 V. Both levels also appeared on the standalone carrier. These observations do not establish a reliable restart procedure. The recovery involved no board controller update, regulator adjustment or FPGA Flash rewrite.

### Which observations helped?

1. **Trace each reading to its source.** The Windows PCIe reader and JTAG both read FPGA SysMon. They cross-check the access paths but share a sensor. The controller also returned 501 valid voltage frames reporting 720 mV. I excluded the separate all-zero telemetry window.
2. **Measure before loading the diagnostic.** In both the high and low captures, the voltage stayed in its original range across the SCW1 load. The first five management requests matched, yet the first valid voltage replies already differed. That moved the investigation earlier in startup.
3. **Record separate milestones.** The LED going out, telemetry returning and the rail recovering happened at different times. Both 12 V inputs had similar steady-state readings. A synchronized trace from power-off through startup is still missing, so the roles of auxiliary power detection, the debug adapter and controller initialization remain unresolved.

### Same routed design, different timing model

I used Vivado 2026.2 to reanalyze **one routed checkpoint from the earlier OpenNIC experiment**. Placement, routing and the physical supply were unchanged.

| Device model | Worst setup slack | Failing setup endpoints | Worst hold slack | Failing hold endpoints |
|---|---:|---:|---:|---:|
| -2L, 0.850 V | +0.009 ns | 0 | +0.006 ns | 0 |
| -2LV, 0.720 V | −1.765 ns | 22,097 | −0.174 ns | 301 |

The older checkpoint also produced bus-skew constraint warnings when reopened across tool versions. This comparison covers setup and hold only. **The failure counts belong to the earlier design. D8 has no complete 0.72 V sign-off.** At the 0.85 V model, [D8 R4](../../d8/results/implementation.txt) had just 23 ps of setup slack and 4 ps of hold slack.

[AMD UG1636 for U45N](https://docs.amd.com/r/en-US/ug1636-alveo-u45n/XDC-Based-Flow) lists -2LV. The [D8 part selection](../../d8/p9/script/board_settings/au45n.tcl) uses -2L. Changing the Vivado part selects a timing model and leaves board power untouched. A separate development path for 0.72 V would first confirm the applicable device rating, then reimplement the design and check timing, CDC, bus skew and hardware behavior at that point.

### My triage sequence

| Observation | Next check |
|---|---|
| Only LED state, DONE or PCIe enumeration available | Record timestamped VCCINT and configuration status before loading the experimental design. Sample at startup and after the OS is ready. |
| Controller telemetry is zero, absent or disagrees with SysMon | Pause load tests. Verify the source, message integrity and timing. Keep invalid windows separate. |
| Both readings stay near 0.72 V | Preserve the setup. Record card revision, controller version, host or carrier, auxiliary power and adapter state. Use diagnostics validated for that operating point. |
| A restart brings back 0.85 V | Keep two spaced readings. Compare two independent cold starts with identical wiring, both early and after the system settles, before resuming load. |
| Controller target and measured voltage disagree | Check the effective supply, feedback, fault status and measurement point. Stop changing targets. |

The missing experiment is a common startup timeline. Keep the carrier, image and power configuration fixed and vary one condition at a time. Power down before changing debug cabling as described in [AMD UG1538](https://docs.amd.com/r/en-US/ug1538-alveo-debug/Connecting-the-Debug-Module). A passive capture of power-management traffic during startup could distinguish an explicit low target, skipped initialization and a mismatch between target and output. An empty capture could also mean recording began too late.

### Contingency plan · Board controller firmware maintenance

**I have not flashed the board controller.** D8 was written to FPGA configuration Flash. The 40 MiB pre-write backup covers that FPGA Flash region only. It cannot restore controller firmware or configuration.

I inspected two historical SN1022 1.1.1.1021 bundles offline, one for Gen3 x16 and one for single Gen4 x8. Their controller application regions matched byte for byte and carried version 3.0.10.1000. The initial board information reply showed 3.0.5. A later [D8S1 query](../../d8s1/#english) confirmed the full version as 3.0.5.1000. The archive checksums matched, but vendor authentication and compatibility with this revision remain unverified.

The historical code considers board identity and stored configuration. It has branches for 720 mV, 850 mV and skipping the target write. Some query paths can return a derived value. These are leads from a different release. The path taken by this card remains unknown, and an update has no demonstrated ability to keep it at 850 mV. The instantaneous VCCINT field in [AMD PG348](https://docs.amd.com/r/en-US/pg348-cms-subsystem/Register-Space) is read-only telemetry.

If the low state keeps returning, these are the decisions I would make before considering a firmware update.

1. **Establish applicability.** Match the actual part number, board revision, full controller version and permitted voltage settings to vendor maintenance documentation. Check stored configuration and skipped initialization first.
2. **Establish recovery.** Preserve controller firmware, settings and board-specific data separately. Confirm a usable recovery path and matching image. Continue with read-only diagnosis if recovery is uncertain.
3. **Check update scope.** The historical release notes describe Linux sfc with devlink or ethtool. The bundle also contains network management firmware, two FPGA stages and a UEFI driver. Establish whether controller-only maintenance is supported and which existing images a bundle could replace. The archived files are research material only.
4. **Define acceptance criteria.** After any future compatible, recoverable update, compare voltage traces across two independent cold starts under identical conditions. Check telemetry, module state, PCIe enumeration and short frames before endurance testing. One successful boot cannot establish a fix.

### Other traps that changed how I test

- **Perfect payloads can hide heavy correction.** In [OPT5](../development/#english) all 2,048 frames per direction passed while one channel accumulated nearly two million symbol errors in 30 seconds. I now compare per-lane deltas, corrected codewords, FCS and payloads.
- **A running clock can coexist with a dead link.** The [30-second Windows observation](../../d8/results/host-optics.txt) showed roughly 322 MHz on both MACs without PCS lock or FEC alignment. Record module state and PHY progress on the same timeline.
- **Check speed as well as endpoint count.** The [two x8 endpoints](../pcie/#english) negotiated Gen3 on this host. Enumeration verified bifurcation. Throughput still needs DMA measurements.
- **An hour can wrap a 32-bit frame count.** Reconcile the [725 samples](../../d8/results/counters.txt) by counter width, timestamp and direction after traffic drains. Sequential JTAG reads also introduce sampling skew.
