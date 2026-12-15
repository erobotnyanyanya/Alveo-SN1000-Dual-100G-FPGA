# D8S2 / P11 · 光模块上电初始化实验
## [English · QSFP power-up initialization experiment →](#english)

2026-12-16 · [D8 baseline](../d8/) · [D8S1 observations](../d8s1/)

**阶段 7 · 顶层综合和网表检查通过，正在布局布线。布局布线、时序及实卡结果待确认。**

[D8S1](../d8s1/) 只能查询状态。两只模块在位且复位释放，LPMode 请求仍为高，两个端口均未锁定。D8S2 试图回答：在启动时逐口核对模块状态并撤销低功耗请求后，两个接收端是否能建立 PCS 锁定和 FEC 对齐？

本次对照完整的本地 P9 构建清单，232 个输入中有 230 个保持一致。以下是其余两个文件的源码快照。公开 D8 的精简清单另计 100 个输入。

- [d8_management.sv](src/d8_management.sv) 加入独立的 50 MHz 初始化状态机和固定请求表。它会主动与板管通信，设计目标是逐口核对模块身份、温度、电压、功耗控制和返回状态，再解除低功耗请求并复读。GPR2 供只读观察。两个主机 x8 端点及 CMAC 数据路径保持不变。
- [n6_config.tcl](script/n6_config.tcl) 将 JTAG USERCODE 设为 0x44385332。此标识来自源码，尚未在实卡上读到。

| 检查 | 阶段 2–7 结果 |
|---|---|
| 双 PCIe 端点与光测互锁 | 仿真通过 |
| 固定请求表 | 5 组离线测试通过，涵盖帧格式与边界、两口历史捕获、D8S1 回包、异常状态拒绝和模拟回包 |
| 对照记录 | 两口分别 60 和 55 次历史捕获，另有 D8S1 的 7 笔回复 |
| UART 交互仿真 | 70 笔交互通过，受测 RTL 摘要与本目录源码一致 |
| 报文级控制器仿真 | 23 组全部通过 |
| 管脚与封装 | 88 项检查全部通过 |
| 只读观测工具 | 7 组协议回放通过，已核对收发两个方向的字序和 32 位计数器回绕处理 |
| Vivado 构建 | 16 份 IP 缓存命中，综合后双 QDMA、双 CMAC 均保留。自动初始化模块估算占 734 LUT、525 FF。[三条约束警告](../docs/development/)待复查 |
| 上电后模块状态、PCS、FEC 及流量 | 待实卡验证 |

### 怎样判断光口是否真的在传数据？

离线回放验证了工具对报文和计数器的解析。上板时，两个端口都要分别记录以下三项。

| 观测项 | 能确认什么 |
|---|---|
| LPMode 引脚读回 | 低功耗请求是否撤销。模块实际功耗仍需单独测量。 |
| 空闲时的 PCS 锁定与 FEC 对齐 | 接收端在没有测试流量时能否保持同步。 |
| 收发流量 | 在已知测试时间内比较收发包数和字节数的增量，处理 32 位计数器回绕后再计算速率。 |

即使两个端口都在空闲时锁定，仍需同时加载流量才能验证双口吞吐。

### 双端点工程配置

已核对 Vivado 工程中的两个 QDMA 5.1 和两个 CMAC 3.1 实例。两个独立的 PCIe 端点各有自己的 PF0，每个端点最高支持 Gen4 x8，数据接口为 512 bit、250 MHz，BAR2 空间为 16 MiB。Gen4 x8 是单个端点的配置上限。D8S1 实卡上两条链路均协商为 Gen3 x8，D8S2 尚未上板。

### 首口读取失败后，第二口还能完成初始化吗？

仿真用历史实卡应答驱动 UART，逻辑时钟为 50 MHz，每比特 434 个时钟周期。测试缩短了操作之间的等待时间，因此不能用仿真耗时推算实卡启动时间。

首口第一次 I²C 读取报错，重试一次成功。状态机随后完成两口初始化，共 70 笔交互、2,328 字节，其中包含 4 次掩码写。两笼 GPIO 的模拟读回值从 `9C/9C` 变为 `99/99`。写请求由 FPGA 内部状态机发起，主机侧诊断窗口仍然只读。

### 写请求发出后没有收到确认，能否重发？

没有收到 ACK 时，控制器无法判断板管是否已经执行了写操作，因此不会自动重发。上面首口重试成功的是读取操作。需要回退时，控制器会先复核两个模块笼的状态和本地引脚。

新增的 23 组报文级控制器仿真全部通过，覆盖上述处理、故障状态下拒绝操作、第二笼拒绝请求，以及暖启动时模块已处于正常功耗模式就跳过重复写入。测试与完整 UART 仿真使用同一份管理 RTL，在报文层注入故障。实卡遇到这些异常时的行为仍待验证。

这个版本包含主动控制逻辑。公开目录供审阅，未提供烧录镜像或操作脚本。主仓库构建命令仍以 D8 为目标。固定请求表通过测试只证明已覆盖的请求和响应符合预期。70 笔交互覆盖模拟响应下的初始化流程，真实模块行为仍需上板测量。

## English

**Stage 7 · Synthesis and netlist checks passed. Place and route is underway. Timing and hardware tests are pending.**

D8S1 observed LPMode high on both cages with modules present and reset released. D8S2 tests whether checking each module and releasing the requests at startup allows PCS lock and FEC alignment to return.

Of the 232 inputs in the full local P9 manifest, 230 remain unchanged. The smaller public D8 manifest covers 100 inputs. This snapshot publishes the two changes. The [management RTL](src/d8_management.sv) adds an active 50 MHz startup sequencer, fixed requests and read-only GPR2 status. The intended sequence checks module identity, temperature, voltage and power controls before releasing and reading back the low-power requests. The [configuration Tcl](script/n6_config.tcl) sets the design USERCODE to 0x44385332. The two host x8 endpoints and CMAC datapaths are unchanged.

The dual-endpoint optical interlock simulation passed. Five offline request-table test groups covered framing and bounds, 115 historical captures across both cages (60 + 55), seven D8S1 replies, rejection of unsafe status and simulated replies. A 70-exchange UART simulation passed with the same RTL digest as this snapshot. Implementation, timing and physical link recovery remain unverified at this stage.

### How can we tell whether a port is carrying traffic?

The read-only monitor passed seven offline protocol replay cases. Checks covered word order in both directions and 32-bit counter wraparound. Hardware tests will record three observations separately for each port.

| Observation | What it establishes |
|---|---|
| LPMode pin readback | Whether the low-power request was released. Actual module power requires a separate measurement. |
| PCS lock and FEC alignment at idle | Whether the receiver stays synchronized without test traffic. |
| Traffic counters | Packet and byte deltas in each direction over a measured interval, accounting for 32-bit wraparound before calculating rates. |

Even if both ports lock at idle, measuring simultaneous throughput requires traffic on both ports at once.

### Can both ports finish initialization after a read error on the first port?

The simulation replayed historical hardware replies at 50 MHz with 434 clock cycles per UART bit. Shortened delays between operations make the elapsed time unsuitable for estimating hardware startup time.

The first I²C read on port one failed and succeeded on the next attempt. The sequencer completed initialization on both ports in 70 exchanges totaling 2,328 bytes, including four masked writes. Simulated GPIO readback changed from `9C/9C` to `99/99`. The FPGA sequencer issued the writes internally. The host diagnostic window remained read-only.

### Dual-endpoint project configuration

The generated Vivado project contains two verified QDMA 5.1 instances and two CMAC 3.1 instances. All 88 pin and package checks passed. Vivado reported 16 IP cache hits. Both QDMAs and both CMACs survived synthesis. The startup sequencer accounts for an estimated 734 LUTs and 525 FFs. [Three constraint warnings](../docs/development/README_EN.md) need review during implementation. Each independent PCIe endpoint has its own PF0, a 512-bit interface at 250 MHz and a 16 MiB BAR2 aperture. Each endpoint is configured for up to Gen4 x8. Both links negotiated Gen3 x8 in the D8S1 hardware test. D8S2 link speeds remain unmeasured.

### What happens if a write acknowledgement is lost?

A missing ACK leaves the controller unable to tell whether the board manager applied the write. It therefore never retries a write automatically. The successful retry on port one above was a read. Before rollback, the controller rechecks both cages and the local pins.

All 23 additional message-level controller simulations passed. They covered these paths, refusal to proceed under fault conditions, rejection at the second cage and skipping redundant writes on a warm start when modules were already in normal power mode. These tests injected faults at the message level using the same management RTL as the full UART simulation. Hardware behavior under these conditions remains unverified.

This is a source snapshot for review. The sequencer can issue control requests. No programming image or deployment procedure is included. The repository build still targets D8.
