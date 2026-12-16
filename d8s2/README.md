# D8S2 / P11 · 光模块上电初始化实验
## [English · QSFP power-up initialization experiment →](#english)

2026-12-16 · [D8 baseline](../d8/) · [D8S1 observations](../d8s1/)

### 整机断电后重新枚举

整机完全断电再开机，Windows 重新枚举出两个 `10EE:9048`，分别挂在两个独立的 PCIe 根端口下。两端最高都支持 Gen4 x8，这次实际协商到的都是 **Gen3 x8**。只读诊断驱动 0.8.0.0 两边都显示 OK，问题码均为 0。

Windows 记录了一次非正常关机，`BugcheckCode=0`，没找到对应的 WHEA 或 BugCheck 事件。60 秒和 300 秒两轮空闲测试都在这次断电之前。

### D8S2 断电后能自己起来了，单向 FEC 纠错偏多

这次整机断电再开机，没发过 FPGA 重载命令。SmartLynq 读到 `USERCODE=0x44385332`、`DONE=1`、`EOS=1`、`BOOT_STATUS=1`，确认是 D8S2 从 Flash 自动启动。

启动记录里第一条 `0x41` 消息长 19 字节。两个口第一次查模块 ID 时板管都回了 `0x05`，各自动重读一次就拿到了完整的模块身份信息。两边 GPIO 都从 `0x9C` 变为 `0x99`，读回 `LPMode=0`。

### 冷启动后第一轮空闲观测 · 60.004 秒

两个口各采了 61 次，次次都锁着。再看 QSFP2 接收端的 FEC 计数，60 个一秒间隔里，每一秒都在纠错。断电前那两轮空闲观测没有出现这种情况。

| 计数增量 | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| 已纠正码字 | 572,434,040 | 0 |
| 不可纠正码字 | 0 | 0 |
| 错误符号 | 680,616,022 | 0 |

QSFP2 共收到 1,171,990,227 个码字，其中 **48.84% 经过 FEC 纠正**。这个比例按码字数算，不能当作比特误码率（BER）。这轮没发测试帧，不能据此判断丢包率。

680,616,022 个错误符号全部落在 FEC lane 0。通道映射一直是 `0xD8`，对照这版 D8S2 的布线，落在 **QSFP2 接收 CH1**。早期 OPT5 出错的是同一端口的 CH2。

### 同一次冷启动，分四段看 QSFP2 接收 CH1

整机只断电启动了一次，之后没动接线、没复位，也没刷卡。下面是 QSFP1 → QSFP2 的四段只读空闲采样，段与段之间有间隔。另有一次采集中断，没计入统计。

| 观测窗口 | 已纠正码字 / 总码字 | 纠正占比 | 不可纠正码字 | CH1 错误符号 |
|---|---:|---:|---:|---:|
| 60.004 秒 | 572,434,040 / 1,171,990,227 | 48.84% | 0 | 680,616,022 |
| 60.002 秒 | 525,074,643 / 1,171,950,911 | 44.80% | 0 | 610,315,278 |
| 60.016 秒 | 370,478,084 / 1,172,185,805 | 31.61% | 0 | 未提供 |
| 60.013 秒 | 258,633,904 / 1,172,164,470 | 22.06% | 0 | 270,866,768 |

前三段两口一直保持锁定，前两段每口各有 61/61 次锁定采样。第三段错误仍集中在 QSFP2 接收 CH1。四段里双向都没有新增不可纠正码字，反向新增纠正码字也为零。

第四段在冷启动约 30 分钟后采集。没改接线、没复位，也没刷卡，纠正码字占比就降到了 **22.06%**。270,866,768 个错误符号仍全部集中在 QSFP2 接收 CH1，另外三路和反向都没新增错误。

四段各有 60 个采样间隔，每个间隔里纠正计数都在涨。即使扣掉启动时的累计值，纠错也一直在发生。表里的百分比按码字计算，不能当作 BER。

前两轮期间 VCCINT 为 0.847–0.850 V，片上温度 55.2–57.9 °C。第二次从 Windows 读链路状态，两路仍是 Gen3 x8，未见 WHEA 事件。

**自动启动、双端点枚举和退出低功耗通过，光路质量未通过。** 四段都没发测试流量。现有记录还分不清问题出在模块、线缆还是接收器。

### 两次启动发给板管的 71 条命令逐字节相同

我把主机上两次 D8S2 的 GPR2 启动记录对了一遍。发给板管的 71 条请求逐字节相同。去掉开头板管主动发来的消息，余下 71 条回包中只有 4 条不同，差别都在温度和电压读数上。

以第一条命令为零点，结合已知的等待时间还原 GPR2 计时字段的回绕，得到两口发出退出低功耗请求的时刻。

| D8S2 启动方式 | QSFP2 | QSFP1 |
|---|---:|---:|
| 主机运行中，只重载 FPGA | 8.285 秒 | 19.642 秒 |
| 整机断电再开机 | 8.286 秒 | 19.650 秒 |

两次发命令的时刻只差 1 ms 和 8 ms。但第一条命令之前，板卡和光模块已经上电多久，表里看不出来。发出请求也不代表模块当时就准备好了。

这版 CMAC 启动时没等两只模块都就绪。只要接收端仍保持对齐，IP 就不会单凭纠错计数高而重启接收器。两次启动时模块的初始温度也有差别。启动顺序、接收端自适应和初温是否影响 CH1，还得分别做对照，目前没有确定根因。

有个对照还没做。等两只模块都就绪后，延迟一段时间，只重启 QSFP2 的接收路径，再比较前后的纠错增量。D8S2 没有单独触发这一步的外部接口。[D8S3](../docs/development/) 已加入自动重启逻辑，尚未上板。

另查了原 D8 在独立底板上的[一小时烤机记录](../d8/results/endurance_verified.txt)。每方向 55 亿帧，FEC 已纠正和不可纠正码字都为零。那次用的是另一版设计和底板，不能拿它和这些 D8S2 空闲观测直接比较来判断故障原因。

### 断电前的 FPGA 单独重载

**D8S2 已从 Flash 加载。** SmartLynq 只触发了一次 FPGA 重载。随后连续读了三次，每次都是 `DONE=1`、`EOS=1`、`USERCODE=0x44385332`。VCCINT 为 0.847–0.850 V。主机没重启，系统日志未见异常。

这次没做整机断电自启动，也没验证 Windows 重新枚举。

**实卡 GPR2 启动记录核验通过。** 两只 FTLC9559REPM 的 GPIO 都从 `0x9C` 变为 `0x99`。两口均为 `ModSelL=0`、`LPMode=0`，供电已使能，复位已释放。

实卡发了 71 次请求，包含 4 次掩码写入。两口首次读模块 ID 时板管各返回一次 `0x05`，FPGA 初始化逻辑对每个模块重读一次就成功了，没有重复写入。

### 首轮空闲观测 · 60 秒

| 光口 | 60 秒内锁定采样 | FEC 码字增量 | 纠正 / 不可纠正增量 | 四路符号错误增量 |
|---|---:|---:|---:|---:|
| QSFP2 | 61/61 | 1,172,046,628 | 0 / 0 | 各 0 |
| QSFP1 | 61/61 | 1,171,888,046 | 0 / 0 | 各 0 |

PCIe 链路指示采了 8 次，每次两个端点都显示连接正常，主机没有新增 WHEA 事件。这轮主机没重启，只读了链路指示。

这 60 秒没发测试帧，只看空闲链路。之前的[一小时满载记录](../d8/results/endurance_verified.txt)来自 D8，D8S2 的吞吐还没测。

### 第二轮空闲观测 · 300 秒

同一次 FPGA 启动，第一轮看了 60 秒，随后另开一个 300 秒的观测窗口。中间没复位，也没写入新参数。两次读出的启动记录逐字节一致。两个窗口分别统计。

| 光口 | 300 秒内锁定采样 | FEC 码字增量 | 纠正 / 不可纠正增量 | 四路符号错误增量 |
|---|---:|---:|---:|---:|
| QSFP2 | 301/301 | 5,859,591,389 | 0 / 0 | 各 0 |
| QSFP1 | 301/301 | 5,859,454,483 | 0 / 0 | 各 0 |

这次两口的 32 位码字计数器都回绕了两次。直接拿末次读数减首次读数会漏计。复核时每秒算一次增量，遇到回绕就按 2³² 取模，再把 300 个间隔的增量加起来。

两路 PCIe 的链路指示各查了 32 次，次次都显示已连接。VCCINT 为 0.847–0.850 V，片上温度为 49.6–57.0 °C。主机没重启，没有新增 WHEA 事件。测完已退出 JTAG 会话。

这轮也没发测试帧，D8S2 吞吐还没测。

**写入和独立读回。** Vivado 写入和校验耗时 11 分 35 秒。独立读回 40 MiB，SHA-256 与预期一致。载荷之后的 4,810,684 字节和写入前相同。

主机启动时间没变，系统日志里没有新增 WHEA 或蓝屏事件。

**位流、调试探针和 MCS 文件的一致性检查通过，回退包也通过了离线验证。** 生成前 DRC 零错误，Bitgen 成功输出 SPIx4 位流。

计划擦写的范围只包括覆盖 D8S2 镜像所需的完整扇区。最后一个扇区里，镜像末尾以后的字节沿用 D8S1 的内容。

**写入前复测的是 D8S1。** JTAG 读回的 USERCODE 和 D8S1 一致，VCCINT 为 0.847–0.850 V。两个端点都协商到 Gen3 x8，驱动状态正常。从本次主机启动到检查时，Windows 没有记录 WHEA 事件。

通过临时 SPI 访问桥读出的 40 MiB 备份，和上次写入 D8S1 后校验过的读回文件逐字节一致。首 4 KiB 和最后一个扇区又分别读了一遍，结果也一致。启用访问桥后没看到 WHEA 事件或异常重启。

**最终实现报告已出，508,948 条可布网络全部布通，布线错误为零。** 布线后的 WNS 为 +0.019 ns，WHS 为 +0.004 ns，和首轮估值一致。最小脉宽裕量为 0.000 ns，最小总线偏斜裕量为 +1.066 ns。

DRC 没有错误或关键警告。对照 D8S1，18 组关键 CDC 源端与目的端组合、3 组 TIMING-7 时钟对均无新增。重新打开最终 DCP，不用缓存重查全部网络，独立 STA 和 DRC 结果与原报告一致。保留 [35-4475 警告及复查记录](../docs/development/)，这版布线可以接受。

三组 QDMA 路径按原始起止引脚和对应时钟逐条复查，121 + 138 + 112 = 371 条全部通过。这批路径的最小建立余量为 +0.191 ns。两路主机端点仍按 Gen4 x8 配置，整机断电后两端均协商为 Gen3 x8。

[D8S1](../d8s1/) 能读到两路 `LPMode` 都是高电平，但改不了。D8S2 在启动时逐个检查模块，确认状态正常后拉低 `LPMode`，再读回来核对。

和本地 P9 工程对照过，232 个输入里 230 个没动，改的两个文件都在下面。公开版 D8 精简过，构建清单里有 100 项。

- [d8_management.sv](src/d8_management.sv) 加入独立的 50 MHz 初始化状态机和固定请求表。它会主动与板管通信，设计目标是逐口核对模块身份、温度、电压、功耗控制和返回状态，再解除低功耗请求并复读。GPR2 供只读观察。两个主机 x8 端点及 CMAC 数据路径保持不变。
- [n6_config.tcl](script/n6_config.tcl) 将 JTAG USERCODE 设为 0x44385332。实卡重载后连续三次读回一致。

| 检查 | 阶段 2–31 结果 |
|---|---|
| 双 PCIe 端点与光测互锁 | 仿真通过 |
| 固定请求表 | 5 组离线测试通过，涵盖帧格式与边界、两口历史捕获、D8S1 回包、异常状态拒绝和模拟回包 |
| 对照记录 | 两口分别 60 和 55 次历史捕获，另有 D8S1 的 7 笔回复 |
| UART 交互仿真 | 70 笔交互通过，受测 RTL 摘要与本目录源码一致 |
| 报文级控制器仿真 | 23 组全部通过 |
| 管脚与封装 | 88 项检查全部通过 |
| 只读观测工具 | 7 组协议回放通过，已核对收发两个方向的字序和 32 位计数器回绕处理 |
| 首轮布线 | 路由器估算 WNS +0.019 ns、WHS +0.004 ns，TNS 和 THS 均为 0 ns |
| 增量布局 | 保持原时钟目标，布局后 WNS 估计为 +0.014 ns |
| 实现检查 | 设计链接、物理映射检查通过，板管新诊断窗口的时钟为 50 MHz |
| 顶层综合 | 16 份 IP 缓存命中，综合后双 QDMA、双 CMAC 均保留。自动初始化模块估算占 734 LUT、525 FF。[三条约束警告](../docs/development/)待复查 |
| FPGA 重载后的模块状态 | 两口 LPMode 均为低电平 |
| PCS、FEC 及流量 | 断电前双口空闲检查通过，冷启动后单向大量纠错，吞吐待测 |

### 引脚电平、链路锁定和实际收包分开看

离线回放验证了工具对报文和计数器的解析。每个端口分三项看。

| 观测项 | 能确认什么 |
|---|---|
| LPMode 引脚读回 | 低功耗请求是否撤销。模块实际功耗仍需单独测量。 |
| 空闲时的 PCS 锁定与 FEC 对齐 | 接收端在没有测试流量时能否保持同步。 |
| 收发流量 | 在已知测试时间内比较收发包数和字节数的增量，处理 32 位计数器回绕后再计算速率。 |

即使两个端口都在空闲时锁定，仍需同时加载流量才能验证双口吞吐。

### 双端点工程配置

已核对 Vivado 工程中的两个 QDMA 5.1 和两个 CMAC 3.1 实例。两个独立的 PCIe 端点各有自己的 PF0，每个端点最高支持 Gen4 x8，数据接口为 512 bit、250 MHz，BAR2 空间为 16 MiB。Gen4 x8 是单个端点的配置上限。D8S1 实卡上两条链路均协商为 Gen3 x8，这次整机断电后也一样。

### 第一笔 I²C 读取就报错了

仿真用历史实卡应答驱动 UART，逻辑时钟为 50 MHz，每比特 434 个时钟周期。测试缩短了操作之间的等待时间，因此不能用仿真耗时推算实卡启动时间。

首口第一次 I²C 读取报错，重试一次成功。状态机随后完成两口初始化，共 70 笔交互、2,328 字节，其中包含 4 次掩码写。两笼 GPIO 的模拟读回值从 `9C/9C` 变为 `99/99`。写请求由 FPGA 内部状态机发起，主机侧诊断窗口仍然只读。

### 写完没收到 ACK，不能直接重发

板管可能已经写完了，只是 ACK 没回来。这时候再发一次，同一笔操作就做了两遍。所以读失败可以重试，写操作收不到 ACK 就不自动重发。需要回退时，先复查两个笼位的状态和本地引脚。

新增的 23 组报文级控制器仿真全部通过，覆盖上述处理、故障状态下拒绝操作、第二笼拒绝请求，以及暖启动时模块已处于正常功耗模式就跳过重复写入。测试与完整 UART 仿真使用同一份管理 RTL，在报文层注入故障。实卡遇到这些异常时的行为仍待验证。

这版的状态机会主动写板管。仿真里只有第一口需要重读，共 70 笔交互。实卡两口各重读一次，共 71 次请求。这里放的是改动过的源码，没有烧录镜像和操作脚本。首页的构建命令编出来的仍是 D8。

## English

**Stage 31 · QSFP2 RX CH1 corrections persisted across four idle captures**

After a full power cycle, Windows enumerated two `10EE:9048` endpoints on separate PCIe root ports. Both advertised Gen4 x8 and negotiated **Gen3 x8**. The read-only diagnostic driver (0.8.0.0) reported OK with problem code 0 on both devices.

Windows logged an unexpected shutdown with `BugcheckCode=0`. There were no corresponding WHEA or BugCheck events. Both idle captures (60 s and 300 s) predate the power cycle.

### D8S2 boots from flash after a power cycle

No FPGA reload command was issued after power-up. SmartLynq read `USERCODE=0x44385332`, `DONE=1`, `EOS=1` and `BOOT_STATUS=1`, confirming that D8S2 booted automatically from flash.

The initial `0x41` message was 19 bytes long. On each port the controller returned `0x05` on the first module ID read. One automatic retry per port returned complete identification data. Both GPIO values changed from `0x9C` to `0x99`, with `LPMode=0` on both modules.

### First idle capture after the cold boot · 60.004 seconds

Both ports showed lock in all 61 samples. The QSFP2 receiver recorded corrections in every one of the 60 one-second intervals. Neither idle capture before the power cycle showed any corrections.

| Counter delta | QSFP1 → QSFP2 | QSFP2 → QSFP1 |
|---|---:|---:|
| Corrected codewords | 572,434,040 | 0 |
| Uncorrectable codewords | 0 | 0 |
| Symbol errors | 680,616,022 | 0 |

FEC corrected **48.84% of the 1,171,990,227 codewords** received at QSFP2. This fraction counts codewords and cannot be interpreted as a bit error rate (BER). No test frames were sent, so this capture gives no packet loss measurement.

All 680,616,022 symbol errors were on FEC lane 0. The lane map stayed at `0xD8`. With the current D8S2 routing, that maps to **QSFP2 RX CH1**. The earlier OPT5 issue affected CH2 on the same receiver.

### Four idle captures after one cold boot

These four read-only captures were separated by gaps. The cabling stayed in place and there were no resets or flash writes after the cold boot. I excluded one interrupted capture. The counters cover QSFP1 → QSFP2.

| Window | Corrected / total codewords | Fraction corrected | Uncorrectable | CH1 symbol errors |
|---|---:|---:|---:|---:|
| 60.004 s | 572,434,040 / 1,171,990,227 | 48.84% | 0 | 680,616,022 |
| 60.002 s | 525,074,643 / 1,171,950,911 | 44.80% | 0 | 610,315,278 |
| 60.016 s | 370,478,084 / 1,172,185,805 | 31.61% | 0 | Not reported |
| 60.013 s | 258,633,904 / 1,172,164,470 | 22.06% | 0 | 270,866,768 |

Both receivers remained locked throughout the first three captures, with 61/61 samples locked on each port in each of the first two. Errors remained concentrated on QSFP2 RX CH1. Neither direction recorded uncorrectable codewords, and the reverse direction recorded no corrections.

About 30 minutes after the cold boot, the fourth capture showed **22.06%** corrected codewords without intervention. All 270,866,768 symbol errors were on QSFP2 RX CH1. The other three lanes and the reverse direction showed no new errors.

The corrected count increased in all 60 intervals of each of the four captures. The increments rule out a stale count left over from startup. The percentages measure the fraction of codewords corrected, not BER.

During the first two captures, VCCINT ranged from 0.847 to 0.850 V and die temperature from 55.2 to 57.9 °C. A second Windows check showed both links still at Gen3 x8 with no WHEA events.

**Flash boot, PCIe enumeration and exit from low-power mode passed. Optical link quality failed.** No test traffic was sent during any of the four captures. These measurements do not distinguish a module fault from a cable or receiver fault.

### Comparing the two D8S2 startup traces

The host stayed up for the first FPGA reload. The second trace came from a full power cycle. All 71 requests to the board controller matched byte for byte. After excluding the unsolicited startup message, only four of the 71 replies differed, all in temperature or voltage readings.

I used the known wait intervals to unwrap the GPR2 timestamps. The table gives the time of each request to leave low-power mode relative to the first command.

| D8S2 startup | QSFP2 | QSFP1 |
|---|---:|---:|
| FPGA reload with host running | 8.285 s | 19.642 s |
| Full power cycle | 8.286 s | 19.650 s |

The requests differed in timing by just 1 ms on QSFP2 and 8 ms on QSFP1. The traces tell us neither how long power had been present before the first command nor when each module became ready.

CMAC startup does not wait for both modules to become ready. While the receiver stays aligned, a high correction count alone does not trigger a receiver restart. The modules also started at different temperatures across the two runs. Startup order, receiver adaptation and initial temperature all warrant separate tests. None has been established as the cause of the CH1 errors.

One experiment would be to wait until both modules are ready, then restart only the QSFP2 receive path after a delay and compare correction rates. D8S2 has no external trigger for that operation. [D8S3](../docs/development/README_EN.md) implements an automatic restart sequence. The hardware test is pending.

For comparison, the original [D8 endurance run](../d8/results/endurance_verified.txt) on the standalone carrier recorded 5.5 billion frames per direction with zero corrected or uncorrectable FEC codewords. The design, platform and traffic conditions differed from the D8S2 idle captures.

**Before the power cycle · Both ports passed two independent idle link checks after a single FPGA reload.**

### First capture · 60 seconds

| Port | Locked samples in 60 s | FEC codeword delta | Corrected / uncorrectable delta | Symbol errors per lane |
|---|---:|---:|---:|---:|
| QSFP2 | 61/61 | 1,172,046,628 | 0 / 0 | 0 on all four |
| QSFP1 | 61/61 | 1,171,888,046 | 0 / 0 | 0 on all four |

Both PCIe link indicators were up in all eight samples. Windows logged no new WHEA events. The host stayed running.

No test frames were sent. The [one-hour line-rate run](../d8/results/endurance_verified.txt) used D8. D8S2 throughput remains unmeasured.

### Second capture · 300 seconds

The FPGA stayed on the same boot for two separate idle captures, first 60 seconds and later 300 seconds. There was no reset or parameter write between captures. The startup records matched byte for byte.

| Port | Locked samples in 300 s | FEC codeword delta | Corrected / uncorrectable delta | Symbol errors per lane |
|---|---:|---:|---:|---:|
| QSFP2 | 301/301 | 5,859,591,389 | 0 / 0 | 0 on all four |
| QSFP1 | 301/301 | 5,859,454,483 | 0 / 0 | 0 on all four |

Both 32-bit codeword counters wrapped twice during the longer capture. To verify the totals, I calculated the difference between consecutive one-second samples modulo 2³² and summed all 300 deltas.

Both PCIe links reported up in all 32 checks. VCCINT ranged from 0.847 to 0.850 V and die temperature from 49.6 to 57.0 °C. The host stayed up with no new WHEA events. The JTAG session is closed.

No test frames were sent in either window. D8S2 throughput remains unmeasured.

### Module initialization

**GPR2 readback.** Both FTLC9559REPM modules went from `0x9C` to `0x99`. Both reported `ModSelL=0` and `LPMode=0`, with power enabled and reset released.

The sequencer issued 71 requests, including four masked writes. The controller returned `0x05` on the first module ID read on each port. Both reads succeeded on the next attempt. No write was repeated. Only one port needed a retry in the 70-exchange UART simulation.

**FPGA reload.** SmartLynq triggered one FPGA reload. Three consecutive reads returned `DONE=1`, `EOS=1` and `USERCODE=0x44385332`. VCCINT measured 0.847–0.850 V. The host kept running and the system log showed no anomalies.

**Flash verification.** Vivado completed Program/Verify in 11 minutes 35 seconds. The SHA-256 digest of the independent 40 MiB readback matched the expected value. All 4,810,684 bytes beyond the payload matched the pre-update contents.

The host boot time was unchanged. Windows logged no new WHEA events or bug checks.

**Pre-update checks on D8S1.** Both PCIe endpoints negotiated Gen3 x8 and both drivers reported normal status. Windows logged no WHEA events between host boot and the check. The JTAG USERCODE matched D8S1 and VCCINT measured 0.847–0.850 V.

The 40 MiB backup taken through the temporary SPI bridge matched the verified D8S1 post-programming readback byte for byte. Separate reads of the first 4 KiB and the final sector also matched. No WHEA events or unexpected reboots were observed after the bridge came up.

**Offline verification.** Vivado generated the SPIx4 bitstream and debug probes after a pre-bitstream DRC run with zero errors. The bitstream, probes and MCS file passed consistency checks. The rollback package also passed offline verification.

The planned update covers only the whole sectors needed for D8S2. The unused tail of the last sector retains the corresponding bytes from D8S1.

Vivado routed all 508,948 routable nets with zero routing errors. Post-route WNS was +0.019 ns and WHS was +0.004 ns, matching the first-pass estimates. Minimum pulse-width slack was 0.000 ns. Minimum bus skew slack was +1.066 ns. DRC reported no errors or critical warnings.

Compared with D8S1, there were no new pairs among the 18 critical CDC source/destination pairs or the three TIMING-7 clock pairs. Reopening the final DCP and checking all nets without cached results confirmed full routing. Independent STA and DRC runs reproduced the original results. The [review of warning 35-4475](../docs/development/README_EN.md) explains why the route was accepted with the warning on record.

All 371 QDMA paths passed review across three groups (121 + 138 + 112). Each check used the original start and end pins and their associated clocks. The minimum setup slack within this set was +0.191 ns. Both endpoints remain configured for Gen4 x8. Negotiated speeds after the reload remain unverified.

At the original clock targets, Vivado estimated +0.014 ns WNS after placement. The first routing pass reported 0 ns for both TNS and THS.

Design linking, physical mapping checks and `opt_design` completed before placement. The new controller diagnostic interface runs at 50 MHz. Vivado used the routed D8S1 checkpoint as the incremental reference.

On the last D8S1 boot, both modules were present and out of reset, but both LPMode pins were high. D8S2 adds a startup sequence to check the modules and drive LPMode low.

Of the 232 inputs in the full local P9 manifest, 230 remain unchanged. The smaller public D8 manifest covers 100 inputs. This snapshot publishes the two changes. The [management RTL](src/d8_management.sv) adds an active 50 MHz startup sequencer, fixed requests and read-only GPR2 status. The intended sequence checks module identity, temperature, voltage and power controls before releasing and reading back the low-power requests. The [configuration Tcl](script/n6_config.tcl) sets the design USERCODE to 0x44385332. The two host x8 endpoints and CMAC datapaths are unchanged.

The dual-endpoint optical interlock simulation passed. Five offline request-table test groups covered framing and bounds, 115 historical captures across both cages (60 + 55), seven D8S1 replies, rejection of unsafe status and simulated replies. A 70-exchange UART simulation passed with the same RTL digest as this snapshot.

### Reading the link diagnostics

The read-only monitor passed seven offline protocol replay cases. Checks covered word order in both directions and 32-bit counter wraparound. Three separate observations matter for each port.

| Observation | What it establishes |
|---|---|
| LPMode pin readback | Whether the low-power request was released. Actual module power requires a separate measurement. |
| PCS lock and FEC alignment at idle | Whether the receiver stays synchronized without test traffic. |
| Traffic counters | Packet and byte deltas in each direction over a measured interval, accounting for 32-bit wraparound before calculating rates. |

Even if both ports lock at idle, measuring simultaneous throughput requires traffic on both ports at once.

### UART simulation with a failed I²C read

The simulation replayed historical hardware replies at 50 MHz with 434 clock cycles per UART bit. Shortened delays between operations make the elapsed time unsuitable for estimating hardware startup time.

The first I²C read on port one failed and succeeded on the next attempt. The sequencer completed initialization on both ports in 70 exchanges totaling 2,328 bytes, including four masked writes. Simulated GPIO readback changed from `9C/9C` to `99/99`. The FPGA sequencer issued the writes internally. The host diagnostic window remained read-only.

### Dual-endpoint project configuration

The generated Vivado project contains two verified QDMA 5.1 instances and two CMAC 3.1 instances. All 88 pin and package checks passed. Vivado reported 16 IP cache hits. Both QDMAs and both CMACs survived synthesis. The startup sequencer accounts for an estimated 734 LUTs and 525 FFs. [Three constraint warnings](../docs/development/README_EN.md) need review during implementation. Each independent PCIe endpoint has its own PF0, a 512-bit interface at 250 MHz and a 16 MiB BAR2 aperture. Each endpoint is configured for up to Gen4 x8. Both links negotiated Gen3 x8 in the D8S1 hardware test. Both links again negotiated Gen3 x8 after the full power cycle.

### Handling a lost write acknowledgement

A missing ACK leaves the controller unable to tell whether the board manager applied the write. It therefore never retries a write automatically. The successful retry on port one above was a read. Before rollback, the controller rechecks both cages and the local pins.

All 23 additional message-level controller simulations passed. They covered these paths, refusal to proceed under fault conditions, rejection at the second cage and skipping redundant writes on a warm start when modules were already in normal power mode. These tests injected faults at the message level using the same management RTL as the full UART simulation. Hardware behavior under these conditions remains unverified.

This is a source snapshot for review. The sequencer can issue control requests. No programming image or deployment procedure is included. The repository build still targets D8.
