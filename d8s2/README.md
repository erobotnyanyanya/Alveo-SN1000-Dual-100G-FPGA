# D8S2 / P11 · 光模块上电初始化实验
## QSFP power-up initialization experiment

2026-12-16 · [D8 baseline](../d8/) · [D8S1 observations](../d8s1/)

**阶段 2 · 源码已生成，部分离线检查通过。尚无实卡结果。**

[D8S1](../d8s1/) 只能查询状态。两只模块在位且复位释放，LPMode 请求仍为高，两个端口均未锁定。D8S2 试图回答：在启动时逐口核对模块状态并撤销低功耗请求后，两个接收端是否能建立 PCS 锁定和 FEC 对齐？

本次对照完整的本地 P9 构建清单，232 个输入中有 230 个保持一致。以下是其余两个文件的源码快照。公开 D8 的精简清单另计 100 个输入。

- [d8_management.sv](src/d8_management.sv) 加入独立的 50 MHz 初始化状态机和固定请求表。它会主动与板管通信，设计目标是逐口核对模块身份、温度、电压、功耗控制和返回状态，再解除低功耗请求并复读。GPR2 供只读观察。两个主机 x8 端点及 CMAC 数据路径保持不变。
- [n6_config.tcl](script/n6_config.tcl) 将 JTAG USERCODE 设为 0x44385332。此标识来自源码，尚未在实卡上读到。

| 检查 | 阶段 2 结果 |
|---|---|
| 双 PCIe 端点与光测互锁 | 仿真通过 |
| 固定请求表 | 5 组离线测试通过，涵盖帧格式与边界、两口历史捕获、D8S1 回包、异常状态拒绝和模拟回包 |
| 对照记录 | 两口分别 60 和 55 次历史捕获，另有 D8S1 的 7 笔回复 |
| UART 交互仿真 | 70 笔交互通过，受测 RTL 摘要与本目录源码一致 |
| 实现与时序 | 待验证 |
| 上电后模块状态、PCS、FEC 及流量 | 待实卡验证 |

这个版本包含主动控制逻辑。公开目录供审阅，未提供烧录镜像或操作脚本。主仓库构建命令仍以 D8 为目标。固定请求表通过测试只证明已覆盖的请求和响应符合预期。70 笔交互覆盖模拟响应下的初始化流程，真实模块行为仍需上板测量。

**Stage 2 · Sources generated, partial offline checks passed. No hardware result yet.**

D8S1 observed LPMode high on both cages with modules present and reset released. D8S2 tests whether checking each module and releasing the requests at startup allows PCS lock and FEC alignment to return.

Of the 232 inputs in the full local P9 manifest, 230 remain unchanged. The smaller public D8 manifest covers 100 inputs. This snapshot publishes the two changes. The [management RTL](src/d8_management.sv) adds an active 50 MHz startup sequencer, fixed requests and read-only GPR2 status. The intended sequence checks module identity, temperature, voltage and power controls before releasing and reading back the low-power requests. The [configuration Tcl](script/n6_config.tcl) sets the design USERCODE to 0x44385332. The two host x8 endpoints and CMAC datapaths are unchanged.

The dual-endpoint optical interlock simulation passed. Five offline request-table test groups covered framing and bounds, 115 historical captures across both cages (60 + 55), seven D8S1 replies, rejection of unsafe status and simulated replies. A 70-exchange UART simulation passed with the same RTL digest as this snapshot. Implementation, timing and physical link recovery remain unverified at this stage.

This is a source snapshot for review. The sequencer can issue control requests. No programming image or deployment procedure is included. The repository build still targets D8.
