# D8 / P9 R4 · Dual PCIe endpoints

后续诊断 / Follow-up · [D8S1 / P10 · Automatic boot and QSFP low-power requests](../d8s1/)

Each endpoint has its own PF0, QID 0 and 512-bit AXI stream at 250 MHz. The optical engine runs independently. Start with the [build instructions](../README_EN.md#build-d8). The [build script](build.py) stages the shell, fetches two upstream inputs and generates the required IP.

| Module | Role |
|---|---|
| [d8_endpoint](p9/src/utility/d8_endpoint.sv) | Local endpoint and control path |
| [d8_qdma](p9/src/utility/d8_qdma.sv) | QDMA integration |
| [d8_c2h](p9/src/utility/d8_c2h.sv) | Single-queue card-to-host path |
| [d8_path_epoch](p9/src/utility/d8_path_epoch.sv) | Per-link reset and drain accounting |

The endpoint, QDMA and C2H files contain modifications to [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell) for the D8 split-endpoint design.

## 2026-12-15 · 独立底板上的 OM4 直连

在同一张 SN1000 上，QSFP1 和 QSFP2 各使用一只 Finisar FTLC9559REPM，通过康宁（Corning）OM4 12 芯 MPO 跳线直连。测试期间主机数据通路关闭。帧载荷按 AXI 端每帧 8192 字节计，线速估算另计前导码、FCS 和帧间隔，共 8216 字节。725 组采样中同时满载的区间为 3604.983 秒。

| 方向 | 发送帧 | 对端校验通过 | FCS 错误 | 估算线速 |
|---|---:|---:|---:|---:|
| QSFP1 → QSFP2 | 5,500,000,000 | 5,500,000,000 | 0 | 100.00 Gb/s |
| QSFP2 → QSFP1 | 5,500,000,000 | 5,500,000,000 | 0 | 100.00 Gb/s |

长测发生在固化前。固化后另行验证了 Flash 启动和双向短测。长测前模块已进行过初始化，不能据此推断冷启动表现。

## 2026-12-16 · Windows 主机

在支持 x8+x8 拆分的 3175X 主机上，两个端点均协商到 Gen3 x8，通过只读检查。实际 Gen4 协商、主机 DMA 吞吐和 Windows 网络接口均未验证。此时两个光口均未锁定。实现报告还有 18 项 Critical CDC，涉及复位和 CMAC 内部路径。
