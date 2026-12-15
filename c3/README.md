# C3 / P5 · 2026-12-14

Early dual-PF design. Offline implementation only.

| RTL | 用途 |
|---|---|
| [n6_rx_limit](n6_rx_limit.sv) | 检查剥除 FCS 后的帧长和有效字节范围，假定末拍有效字节从低位连续排列 |
| [n6_monitor](n6_monitor.sv) | 采集 CMAC 诊断计数 |
| [n6_arm_reset](n6_arm_reset.sv) | 跨时钟传递复位请求 |

本阶段完成离线布线，QDMA 跨时钟和外部复位仍需验证。以上文件从 P5 源码快照提取。它们依赖外围设计，无法单独生成完整板卡镜像。
