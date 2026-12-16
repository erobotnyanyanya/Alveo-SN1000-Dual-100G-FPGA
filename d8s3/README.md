# D8S3 · 单独重启 QSFP2 接收端

## [English · QSFP2 RX restart experiment](README_EN.md)

D8S2 整机断电再开机，两口都能锁住，QSFP2 的 CH1 却一直在纠错。放着不动，四次采样里纠正过的码字占比就从 48.84% 降到了 22.06%。光看数字往下掉，分不清是重启起了作用，还是多等了一会儿。

这版在同一次启动里留了四张计数器快照。两只模块初始化完成、两口连续锁定 2 秒后，先测 60 秒空闲链路。确认 DMA 和光口自测都空闲，再给 QSFP2 的四路 GTM RX 发一次复位脉冲（125 MHz，16 拍）。等复位响应、重新锁定并稳定 2 秒，再测 60 秒。每段各算各的增量，避免把复位清零当成纠错消失。PCIe 和 TX 没接这根复位线，对端仍可能短暂报故障。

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

```sh
python d8s3/prepare.py out/p12 --upstream out/p9
```

输出目录必须是新目录。[脚本](prepare.py) 按 [D8 清单](../d8/p9/manifest.json) 和 [D8S3 差异清单](overlay.json) 校验并组装源码，到此为止。原有 D8 构建脚本仍然只构建 D8。

[综合、布局布线和上板记录](../docs/development/#d8s3) · [返回首页](../README.md)
