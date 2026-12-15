# D8S1 / P10 · 上电诊断与低功耗请求
## [English · Power-up diagnostics and QSFP low-power requests →](#english)

2026-12-16 JST · [中文](#中文) · [D8 / P9](../d8/) · [开发实录 / Diary](../docs/development/)

## 中文

**这次开机自动加载了 D8S1。两个 PCIe 端点正常，两个光口都没有锁定。** 七笔板管查询首次把这次启动后的低功耗请求和光口状态放在同一轮实验里。两口的 LPMode 都为高。还需验证解除请求后链路能否恢复。

### 为什么单独做诊断版

D8 一小时长测前，两只模块已收到退出低功耗的请求，切换 FPGA 设计时板卡一直供电。主机上重新启动后仍有 MAC 时钟，接收端却没有块锁定。为了看清楚启动后的状态，我保留了两个主机端点和两套 CMAC，把 FPGA 侧的 CMS 串口主控换成固定查询接口 GPR1。这个变化也会改变启动握手和轮询行为，因此不能把 D8S1 的读数直接当作 D8 当时的状态。

对照公开 D8 的 [100 项输入](../d8/p9/manifest.json)，其中 98 项的 SHA-256 与 P10 一致。此目录保留另外两项的实测版本。

| 变更文件 | 作用 |
|---|---|
| [d8_management.sv](src/d8_management.sv) | 保留 SysMon 和 50 MHz 时钟，增加独立的 JTAG AXI 查询窗口。上电默认不发送请求，仅允许五种预置查询。没有模块 GPIO 写入或自动解除低功耗功能。 |
| [n6_config.tcl](script/n6_config.tcl) | JTAG USERCODE 改为 0x44385331。主机 ABI 和构建字段沿用 D8，单看 BAR2 无法区分两个版本。 |

这里发布的是源码差异和脱敏后的结果。首页构建命令仍生成 D8。D8S1 使用独立的实现和检查流程，直接替换文件会触发 D8 的摘要及身份检查。没有上传配置镜像、板卡备份或原始设备日志。

### 从写入到重新开机

| 检查 | 结果 |
|---|---|
| 实现 | WNS +0.019 ns，WHS +0.007 ns，仍有 18 项 Critical CDC 需要复核 |
| FPGA 配置 Flash | 05:27 写入校验并独立回读 40 MiB。前 37,099,604 字节匹配镜像有效载荷，其后 4,843,436 字节与写前一致。板管固件未改动。 |
| 启动方式 | 关机约 30 秒后开机，市电保持连接。未手动重载 FPGA。尚未验证完全断电后的重复启动。 |
| 配置与供电 | JTAG USERCODE 0x44385331，DONE / EOS 均为 1，未见配置 CRC 错误。VCCINT 0.847–0.850 V，末次结温 50.2 °C。 |
| Windows | 两端均为 Gen3 x8，只读诊断驱动 0.8.0.0 均为 Code 0。05:35:24–05:43:43 未记录 WHEA 事件。未运行 DMA，驱动不提供网络接口。 |

### 七次查询看到了什么

先读一次板管版本，再分别读取两口 GPIO、两口 CMS 状态，最后复读两口 GPIO。七笔回复都通过校验。完整板管版本为 3.0.5.1000。以下按挡板标记列出。

| 项目 | QSFP1 | QSFP2 |
|---|---:|---:|
| 两次 GPIO / CMS | 0x9C / 0x07 | 0x9C / 0x07 |
| 模块在位、供电使能、复位释放 | 是 | 是 |
| 当前过流指示 | 无 | 无 |
| LPMode 低功耗请求 | **1** | **1** |
| MAC 时钟 | 322.2656 MHz | 322.2656 MHz |
| 30.009 秒内的 31 次观测 | PCS 0/20，FEC 未对齐 | PCS 0/20，FEC 未对齐 |
| 接收码字 | 0 | 0 |
| 另一次 12 秒密集采样的 RX 复位活动组数 | 15 | 16 |

复位活动来自状态变化标记，不能换算成精确脉冲数。无锁定、无码字时无法计算 BER。LPMode 高表示板管请求低功耗，模块的实际工作状态还受内部覆盖位影响。这次没有读取模块字节 93、实际功耗或输出光功率。

### [D8S2 · 下一项实验](../d8s2/)

已离线对照历史实测，核对了两个笼位的固定请求表。下一版计划逐口确认模块身份、温度、电压及功耗控制位，撤销低功耗请求后复读，再观察两边的 PCS、FEC 和接收码字。此阶段尚无 D8S2 上板结果。

## English

**D8S1 loaded automatically on this boot. Both PCIe endpoints enumerated, while neither optical receiver achieved block lock.** Seven verified controller replies showed LPMode asserted on both cages. Whether releasing the requests restores the links remains an open question.

### What changed

Before the D8 endurance run, both modules had already received requests to leave low-power mode. Power remained applied while the FPGA design changed. To inspect the state after a host shutdown, I kept both host endpoints and CMACs and replaced the FPGA-side CMS serial master with GPR1. This changes startup handshakes and polling. The observations apply to D8S1 and cannot establish the earlier D8 pin states.

Of the [100 public D8 inputs](../d8/p9/manifest.json), 98 match P10 by SHA-256. This directory contains the other two source files. [Management RTL](src/d8_management.sv) retains SysMon and the 50 MHz clock, adding an independent JTAG AXI window for five fixed queries. It stays idle at power-up and cannot write module GPIOs or release LPMode. [Configuration Tcl](script/n6_config.tcl) changes the JTAG USERCODE to 0x44385331. The host ABI and timestamp are unchanged, so BAR2 alone cannot distinguish D8S1 from D8.

This is a source delta with sanitized results. The main build command still targets D8. D8S1 had a separate implementation and verification flow. Direct substitution would fail the D8 digest and identity checks.

### Boot and link observations

- Implementation slack was +0.019 ns setup and +0.007 ns hold. Eighteen Critical CDC findings remain for review.
- Independent readback covered 40 MiB of FPGA configuration Flash. The first 37,099,604 bytes matched the payload and the remaining 4,843,436 matched their pre-write contents. Board controller firmware was unchanged.
- The host was off for about 30 seconds with AC connected. No manual FPGA reload followed. JTAG confirmed 0x44385331, DONE and EOS asserted, and no configuration CRC error. Repeated starts after removing AC remain untested.
- VCCINT measured 0.847–0.850 V. The last junction temperature sample was 50.2 °C. Both links negotiated Gen3 x8. Both read-only Windows diagnostic drivers reported version 0.8.0.0 and Code 0. No WHEA events were recorded from 05:35:24 to 05:43:43 JST. No DMA or network interface was exercised.
- The seven replies covered controller version 3.0.5.1000, two GPIO reads, two CMS reads and two repeat GPIO reads. Each cage returned GPIO 0x9C and CMS 0x07. Both modules were present, power enabled, reset released, no current overcurrent indication, and **LPMode high**.
- Both MAC clocks measured 322.2656 MHz. All 31 observations per port over 30.009 seconds showed local fault, 0/20 PCS locks, no FEC alignment and zero codewords. A separate 12-second trace showed 15 reset activity groups on QSFP1 and 16 on QSFP2. These are sampled activity groups. BER cannot be inferred without lock.

### [D8S2 · Next experiment](../d8s2/)

LPMode is a request. Module byte 93, actual power consumption and optical output were not measured. The fixed request tables for both cages have been compared offline with earlier captures. The next design aims to check each module’s identity, temperature, voltage and power controls, release the requests, read back the state and compare PCS lock, FEC alignment and codeword counts. No D8S2 hardware result is available at this milestone.
