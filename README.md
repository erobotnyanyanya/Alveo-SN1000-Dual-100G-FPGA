# SN1000

Independent experiments on the AMD Alveo SN1000 (U45N) · 双口 100GbE、PCIe 与 Windows 主机实验

本项目记录从调试转接板、光口验证到双 PCIe 端点的开发过程。部分设计基于 Xilinx 的 [OpenNIC Shell](https://github.com/Xilinx/open-nic-shell)。本仓库由独立开发者维护，与上游项目无隶属关系。

按实验阶段整理历史快照，提交日期为整理日期。公开范围包括可离线运行的测试、部分 RTL 和双层转接板制板文件。完整板级工程、厂商 IP、固件与主板设计资料不在发布范围内。

## 开发记录 / Milestones

- **2026-11-15 · [ADK2 双层转接板](hardware/adk2-2l/)** — SmartLynq adapter, fabrication files only. Static checks passed, hardware unverified.
