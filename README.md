# SN1000

Independent experiments on the AMD Alveo SN1000 (U45N) · 双口 100GbE、PCIe 与 Windows 主机实验

本项目记录从调试转接板、光口验证到双 PCIe 端点的开发过程。部分设计基于 Xilinx 的 [OpenNIC Shell](https://github.com/Xilinx/open-nic-shell)。本仓库由独立开发者维护，与上游项目无隶属关系。

按实验阶段整理历史快照，提交日期为整理日期。公开范围包括可离线运行的测试、部分 RTL 和双层转接板制板文件。完整板级工程、厂商 IP、固件与主板设计资料不在发布范围内。

## 开发记录 / Milestones

- **2026-11-15 · [ADK2 双层转接板](hardware/adk2-2l/)** — SmartLynq adapter, fabrication files only. Static checks passed, hardware unverified.
- **2026-12-13 · [双口转发与光测](optics/)** — Store-and-forward and optical traffic generator with two XSim tests.
- **2026-12-13 · [Windows QDMA](host/qdma_abi/)** — Offline descriptor and streaming ring tests in C17.
- **2026-12-14 · [C3 / P5](c3/)** — Dual-PF experiments, receive limits, diagnostics and reset handling.
- **2026-12-15–16 · [D8 / P9](d8/)** — One hour of bidirectional 100GbE on a standalone board. Separate host test confirmed two Gen3 x8 links with read-only access.
- **2026-12-16 · P10 / D8S1（进行中）** — Investigating cold-start optical lock. 离线诊断版本已进入综合阶段，目标是区分板管初始化和光口锁定问题。尚无该版本上板结论，本次仅发布进度。

## 许可 / Licensing

The optics directory uses [CERN-OHL-S-2.0](LICENSES/CERN-OHL-S-2.0.txt). Its external dependency [Taxi](https://github.com/fpganinja/taxi) retains its own notices. The adapter fabrication files are separate from the software and RTL licenses.

The host, C3 and D8 code published here uses [Apache-2.0](LICENSES/Apache-2.0.txt). D8 includes modified Xilinx OpenNIC Shell modules. Original copyright notices are retained.
