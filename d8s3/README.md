# D8S3 · 单独重启 QSFP2 接收端

## [English · QSFP2 RX restart experiment](README_EN.md)

D8S2 整机断电再开机，两口都能锁住，QSFP2 的 CH1 却一直在纠错。放着不动，四次采样里纠正过的码字占比就从 48.84% 降到了 22.06%。光看数字往下掉，分不清是重启起了作用，还是多等了一会儿。

这版在同一次启动里留了四张计数器快照。两只模块初始化完成、两口连续锁定 2 秒后，先测 60 秒空闲链路。确认 DMA 和光口自测都空闲，再给 QSFP2 的四路 GTM RX 发一次复位脉冲（125 MHz，16 拍）。等复位响应、重新锁定并稳定 2 秒，再测 60 秒。每段各算各的增量，避免把复位清零当成纠错消失。PCIe 和 TX 没接这根复位线，对端仍可能短暂报故障。

控制器每轮只发一次请求。CMAC 内部还有个 750 ms 的看门狗，超时后可能重试。要数接收端实际复位了几次，光看控制器的请求计数不够。

[第一次上板](../docs/development/#d8s3-restart)读到的是 `BOTH_CLEAN`。重训前后两个空闲窗口都没有纠错，没能复现 CH1 的问题，也就看不出重训有没有用。

## 编译 D8S3

在仓库根目录执行。参考环境为 Python 3.10+、Vivado 2026.2，安装 `xcu26-vsva1365-2L-e` 器件支持，确认 QDMA 5.1、CMAC UltraScale+ 3.1 等 IP 的许可可用于生成 bit。加载 Vivado 环境，或用 `--vivado` 指定可执行文件。输出目录选短一点的英文路径，不带空格。

```sh
python -B d8s3/build.py out
```

[构建脚本](build.py) 首次运行会下载 [两份固定版本的上游文件](../NOTICE.md)，按 [D8 清单](../d8/p9/manifest.json) 和 [D8S3 差异清单](overlay.json) 校验源码。离线机器可以加 `--upstream out/p9`，也可以给出对应版本的 OpenNIC Shell 根目录。全量布局布线不需要 D8S2 的 DCP。

成功后到 `out/p12/r4/` 下找 `n6_44385333_lab.bit` 和 `n6_44385333_lab.ltx`。脚本到这里结束，不连接板卡。**上板前先核实 VCCINT 稳定在 0.85 V**，详见[板级排障](../docs/bring-up/)。

### 分段跑

下面这组命令和上面的一键构建二选一。首次运行用新目录，续跑时沿用同一个目录。

```sh
python -B d8s3/build.py out --until synth
python -B d8s3/build.py out --start route --until check
python -B d8s3/build.py out --start bit
```

| 阶段 | 主要工作 |
| --- | --- |
| `prepare` | [组装源码](prepare.py)，只跑这一步无需 Vivado |
| `project` | 建工程，核对两套 QDMA、管脚和调试 IP |
| `synth` | [生成 IP 和综合检查点](flow/synth.tcl) |
| `route` | [重新链接网表](flow/link.tcl)，优化、布局、布线，输出时序和 [RX 路径记录](flow/audit_rx.tcl) |
| `check` | [核对报告](validate.py)，重新打开布线检查点，逐条复查 QDMA 的 TIMING-16 路径 |
| `bit` | 续跑时先重做检查，再[导出 bit 和探针](flow/bit.tcl)，核对器件、USERID 和探针布局 |

布局估计看 `placed.rpt`，最终时序看 `timing.rpt`。同目录下还有 `route_status.rpt`、`bus_skew.rpt`、`pulse_width.rpt`、`drc.rpt`、`cdc_details.rpt` 和 `methodology_recheck.tsv`。检查器沿用 D8S2 的 CDC 目的端和 TIMING-7 时钟对作对照，原有告警仍需复核。时序失败或出现新的关键告警时，先看对应报告。源码或约束有改动时另开输出目录。

[开发日志和实测进度](../docs/development/#d8s3)

<a id="readback"></a>

## 上板读重训前后的计数

D8S3 在 FPGA 启动后自己跑一轮。四张快照会留在板上，晚点接 JTAG 也能读。重复执行读回命令不会再触发重训，也不会清计数。

用同一次构建出的 bit 和 LTX。这里按从 Flash 启动的状态检查，VCCINT 应稳定在 0.85 V。两只模块按[烤机接法](../README.md#两个光口两种收发器)直连，两路主机 PCIe 都要在线，DMA 和发包自测保持空闲。在 Vivado Hardware Manager 里打开目标，选中要读的 XCU26。把 Tcl Console 的当前目录切到仓库根目录，执行下面两行。

```tcl
source d8s3/readback/observe.tcl
::d8s3::readback out/p12/r4/n6_44385333_lab.ltx out/run01
```

每次用新目录。[读回脚本](readback/observe.tcl)会等控制器跑完，最多等 280 秒。48 个字的寄存器窗口连读两遍，分别存到 `trial.hex` 和 `trial_confirm.hex`，采样记录存到 `observe.log`。脚本只在本地关联探针，读板上状态和计数，不读板管串口抓包。

想接着看两个口的实时计数，在命令末尾加 `60` 或 `300`。例如 `::d8s3::readback out/p12/r4/n6_44385333_lab.ltx out/run02 300` 会用 VIO 再采五分钟。重训前后的两个窗口仍各是 60 秒。

回到系统终端，在仓库根目录跑[解码脚本](readback/report.py)。看带五分钟采样的那份，把目录换成 `out/run02`。

```sh
python -B d8s3/readback/report.py out/run01
```

先看 `S3_PRE` 和 `S3_POST`。两行分别列出 QSFP2 重训前后的已纠正码字数、总码字数、不可纠正码字数和 CH1–CH4 符号错误增量。百分比是纠正过的码字占比，不能当 BER。每个窗口单独按 32 位回绕算差值，五分钟实时采样则逐秒累加，跨两次回绕也能算。

| 判定 | 怎么看 |
| --- | --- |
| `BOTH_CLEAN` | 前后都没错，没复现故障 |
| `CH1_TO_ZERO` | 前面只有 CH1 在纠错，后面没有新增，单凭这一轮还不能定因 |
| `POST_ERRORS` | 重训后仍有错误或出现新错误 |
| `PRE_OTHER_ERRORS` | 前面有其他类型的错误，后面没错 |

脚本返回非零时，先看 `phase`、`error`、`issued`、`rx_seen`、`tx_seen` 和 `relock_ms`。读回时还会检查镜像标识、启动状态、电压和温度。超时或两次读数不一致都不能算通过。这组测试不测 DMA 吞吐。

没有板卡也能跑 `python -B d8s3/readback/test_observe.py`，需要 Python 3.10+ 和 tkinter/Tcl。[测试脚本](readback/test_observe.py)用模拟的 AXI、SysMon 和 VIO 应答跑完整个 Tcl 入口。实验室实测用的是另一套连接封装，公开版入口目前只做过离线测试。

## 跑仿真

在仓库根目录执行。用 Python 3 和 Vivado 自带的 XSim，已在 2026.2 测试。加载 Vivado 环境后直接跑，也可以在命令后加 `--vivado` 指定含 `bin` 和 `data` 的安装目录。

```sh
python -B d8s3/sim/run.py check
python -B d8s3/sim/run.py
```

第一条只用 Python 校验源码。第二条跑全部测试，也可以单独选一项。

| 参数 | 测试内容 |
| --- | --- |
| [rx](sim/s3_tb.sv) | 13 个场景，检查复位脉宽、互锁、失锁和超时处理 |
| [readback](sim/readback_tb.sv) | 注入 32 位回绕，跨时钟域抓取快照，带反压连续读两遍 48 个字，再用 [Python](sim/check.py) 核对 |
| [uart](sim/uart_tb.sv) | 50 MHz、每比特 434 拍，模拟首个模块第一次读 ID 失败，检查重试、两笼就绪和复位后就绪信号撤销 |

串口测试按公开 RTL 的应答条件生成回包，缩短了等待时间。它和原来用抓包做的回放用的是两套数据，不能独立校验板管命令表。读回测试里 CH1 从有错到零是特意喂进去的模拟数据。

## 看源码

从 [顶层](src/open_nic_shell.sv) 顺着 [模块就绪信号](src/d8_management.sv) 找到 [控制器和读回窗口](src/n6_board.sv)。接收复位经过 [CMAC 子系统](src/cmac_subsystem/cmac_subsystem.sv)，快照逻辑在 [CMAC 封装](src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv) 末尾。仿真直接取这两处的控制器和采样模块。

这份目录包含相对 [D8](../d8/p9/) 改过的全部六个文件，包括 [版本标识](script/n6_config.tcl)。不用先叠加 D8S1 或 D8S2。要拼出完整源码树，按 [上游依赖说明](../NOTICE.md) 准备好 OpenNIC Shell，也可以复用 D8 准备阶段生成的 p9 目录。
