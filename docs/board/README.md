# Alveo SN1000 / SN1022 · XCU26 FPGA 引脚与通道参考（D8–D8S4）

**[English →](README_EN.md)** · [项目首页](../../README.md) · [PCIe 拆分](../pcie/) · [板级排障](../bring-up/) · [开发日志](../development/)

**挡板上的 QSFP2 是逻辑 PORT 0。** 从顶层 `qsfp_*[3:0]` 往里追，四路 GTM 接到 `cmac_port[0]` 下的 CMAC0，再由主机端点 0 走插槽低八路 `pcie_*[7:0]`。QSFP1 对应 `qsfp_*[7:4]`、四路 GTY、CMAC1 和主机端点 1。两边都用本地 PF0 和 QID 0，主机上可读 [BAR2 + `0x500C`](../../d8/p9/src/utility/d8_endpoint.sv#L476-L479) 核对端口号。

本表按公开 D8 至 D8S4 工程中的 `xcu26-vsva1365-2L-e` 整理，球位指 FPGA 封装引脚。表中“RTL 定义”包括源码、IP 配置和 XDC 约束，“实卡观测”来自已公开的测试记录，“待确认”表示还缺少对应证据。

> **上板前先量 VCCINT。** D8 到 D8S4 用的是 0.85 V 时序模型。这张卡曾在 DS12 黄灯熄灭后连读十次仍为 0.721 V。电压在 0.72 V 附近或读数不明时，先别加载这些位流或打流，见[板级排障](../bring-up/)。

---

## 1. 约束文件口径与 124 个显式球位汇总

[D8](../../d8/dual_x8/link.tcl#L29-L30)、[D8S3](../../d8s3/flow/link.tcl#L33-L34) 和 [D8S4](../../d8s4/flow/link.tcl#L33-L34) 都加载 [au45n 目录](../../d8/p9/constr/au45n/)下的四份约束。

- [`pins.xdc`](../../d8/p9/constr/au45n/pins.xdc)（以 `-unmanaged` Tcl 方式读入，使文件内的 `if` 条件分支生效）：共给出 **122 个**唯一显式封装球位（`PACKAGE_PIN`）。文件末尾第 `220–228` 行被注释掉的 QSPI Flash（`spi_flash_*`）及第 `133–151` 行被注释掉的旧 GTM 约束均未生效，不计入本手册。
- [`n6_clock.xdc`](../../d8/p9/constr/au45n/n6_clock.xdc#L1-L3)：给出 **2 个**唯一显式球位（300 MHz 差分系统时钟）。
- [`timing.xdc`](../../d8/p9/constr/au45n/timing.xdc#L18-L29) 与 [`general.xdc`](../../d8/p9/constr/au45n/general.xdc#L18-L27)：定义三路 PCIe 参考时钟周期、跨时钟最大路径延迟及 `SPIx4`（`1.8 V`、`72.9 MHz`）位流配置属性，不含额外球位。

| 接口分组 | 显式球位数 | 构成明细（均按 FPGA 视角定方向） | 命中 `pin_map.txt` | 依据级别 |
|---|---:|---|---:|---|
| PCIe（双主机 + 板内 Arm） | 88 | 主机槽 `0..15` 收发 P/N `64` + 板内 Arm `16..23` 收发 P `16` + 参考时钟 `[2:0]` P/N `6` + 复位 `[1:0]` `2` | 88 / 88 | `RTL 定义` |
| 光口数据与参考时钟 | 30 | `QSFP2` GTM `[3:0]` 收发 P `8` + `QSFP1` GTY `[7:4]` 收发 P/N `16` + GTM 参考时钟两对 P/N `4` + GTY 参考时钟 `[1]` P/N `2` | 22 / 30 | `RTL 定义` |
| 板管接口（CMS 卫星口） | 4 | `satellite_gpio[1:0]` 输入 `2` + `satellite_uart_0_rxd` 输入 `1` + `satellite_uart_0_txd` 输出 `1` | 0 / 4 | `RTL 定义` |
| 板级系统时钟 | 2 | `sysclk_300_p / sysclk_300_n` 差分输入 `2` | 0 / 2 | `RTL 定义` |
| **合计** | **124** | **`pins.xdc` 122 项（含条件分支 6 项）+ `n6_clock.xdc` 2 项** | **110 / 124** | — |

查阅下方引脚表时请留意四条边界：

1. [pin_map.txt](../../d8/dual_x8/phy/t1/pin_map.txt) 共 176 行，按球位列出封装功能名和片内 SITE。124 个显式球位中能查到 110 个。余下 14 个是 QSFP2 的 8 个 GTM 数据 P 端、4 个板管引脚和 2 个系统时钟引脚。这些球位有 XDC 约束，表里查不到的 Bank 和 SITE 留空。静态核对不能代替实板通断测试。
2. **差分球位按 P / N 排列。** QSFP2 的数据通道 0–3 和板内 Arm 的 PCIe 数据通道 16–23 在 RTL 里都有 P、N 两端，XDC 只显式指定 P 端。表里的“—”表示缺少显式球位或查表信息，不能当作悬空。要查 N 端，请看 Vivado 实现结果，别按相邻球号猜。
3. **信号方向视角**：全部表格统一采用 **FPGA 视角**——收发器 `RX`、各类参考时钟与系统时钟、`PERST#` 复位、`satellite_uart_0_rxd` 及 `satellite_gpio[1:0]` 均为输入（`IN`）；收发器 `TX` 与 `satellite_uart_0_txd` 为输出（`OUT`）。
4. **顶层端口继承一致性**：顶层模块 [`d8/p9/src/open_nic_shell.sv`](../../d8/p9/src/open_nic_shell.sv#L5-L84) 与 [`d8s3/src/open_nic_shell.sv`](../../d8s3/src/open_nic_shell.sv#L5-L90)（`D8S4` 直接沿用后者）对外暴露的物理端口名、位宽与切片下标完全一致。

---

## 2. 双 100GbE 光口通道与参考时钟（30 个显式球位）

### 2.1 挡板笼位到片内实例的总映射

[`open_nic_shell.sv`](../../d8s3/src/open_nic_shell.sv#L49-L90) 用 `genvar i = 0, 1` 生成两路 `cmac_port[i]`，将 `qsfp_*[4*i +: 4]` 与 `d8_endpoint`、`cmac_subsystem` 一一绑定：

| 挡板丝印 | 逻辑端口 / `CMAC_ID` | 顶层数据切片 | 收发器家族与硬核 | 单通道线速 / MAC 时钟 | 绑定主机端点 | 验证状态 |
|---|---|---|---|---|---|---|
| `QSFP2` | `PORT 0` / `0` | `qsfp_rx*/tx*[3:0]` | 4 × GTM · `CMACE4_X0Y1` | `25.78125 Gb/s` NRZ / `322.265625 MHz` | `d8_host0`（`PCIE4CE4_X0Y1`） | `RTL 定义` + 双口光环回 `实卡观测` |
| `QSFP1` | `PORT 1` / `1` | `qsfp_rx*/tx*[7:4]` | 4 × GTY · `CMACE4_X0Y0` | `25.78125 Gb/s` NRZ / `322.265625 MHz` | `d8_host1`（`PCIE4CE4_X0Y0`） | `RTL 定义` + 双口光环回 `实卡观测` |

注意区分速率与参考时钟：表中的 `25.78125 Gb/s`（CAUI-4 单路 NRZ 线速）和 `322.265625 MHz`（CMAC 输出给数据面的 `gt_txusrclk2` / `cmac_clk`）**不是**板级 GT 参考时钟频率；两套 CMAC IP 脚本（[`cmac_usplus_0_au45n.tcl`](../../d8/p9/src/cmac_subsystem/vivado_ip/cmac_usplus_0_au45n.tcl#L23)、[`cmac_usplus_1_au45n.tcl`](../../d8/p9/src/cmac_subsystem/vivado_ip/cmac_usplus_1_au45n.tcl#L23)）设定的 `GT_REF_CLK_FREQ` 均为 `161.1328125 MHz`，DRP 与初始化时钟 `init_clk` 为 `125 MHz`。在 [`timing.xdc`](../../d8/p9/constr/au45n/timing.xdc#L23-L28) 中，每路 `250 MHz` `axis_aclk` 到 `cmac_clk` 设有 `4.000 ns`、反向设有 `3.103 ns` 的 `set_max_delay -datapath_only` 约束。

### 2.2 光口参考时钟与条件约束（6 个显式球位）

[`pins.xdc`](../../d8/p9/constr/au45n/pins.xdc#L32-L42) 先计算 `set num_ports [llength [get_ports qsfp_refclk_p]]`。在双口顶层下 `qsfp_refclk_p` 位宽为 `2`，两个 `if` 分支均生效：

| 顶层信号（`P / N`，均 `IN`） | 球位（`P / N`） | Bank 与封装功能 | 片内 `SITE` | 生效条件与用途 | XDC 行号 |
|---|---|---|---|---|---|
| `dual0_gt_ref_clk_p / _n` | `G10 / G9` | Bank `234` · `MGTREFCLKP/N_234` | `GTM_REFCLK_X0Y1` | `$num_ports >= 1`；供 `CMAC_ID 0`（`QSFP2`）GTM `dual0` | [`pins.xdc#L35`](../../d8/p9/constr/au45n/pins.xdc#L35), `#L34` |
| `dual1_gt_ref_clk_p / _n` | `J10 / J9` | Bank `233` · `MGTREFCLKP/N_233` | `GTM_REFCLK_X0Y0` | `$num_ports >= 1`；供 `CMAC_ID 0`（`QSFP2`）GTM `dual1` | [`pins.xdc#L37`](../../d8/p9/constr/au45n/pins.xdc#L37), `#L36` |
| `qsfp_refclk_p[1] / _n[1]` | `P9 / P8` | Bank `231` · `MGTREFCLK0P/N_231` | `GTYE4_COMMON_X0Y7` | `$num_ports >= 2`；供 `CMAC_ID 1`（`QSFP1`）GTY Quad | [`pins.xdc#L41`](../../d8/p9/constr/au45n/pins.xdc#L41), `#L40` |
| `qsfp_refclk_p[0] / _n[0]` | `— / —` | `—` | `—` | 顶层端口保留并传入 `cmac_port[0]`，`CMAC_ID 0` 内部未接，**无球位约束** | — |

### 2.3 光口收发数据通道（24 个显式球位）与 `GTM_DUAL` 条件重定位

| 挡板 / 逻辑口 | 顶层下标 | RX 输入球位（`P / N`） | TX 输出球位（`P / N`） | Bank 与封装功能（RX / TX） | 片内 `SITE` | XDC 行号 |
|---|---:|---|---|---|---|---|
| `QSFP2` / `PORT 0` | `qsfp_*[0]` | `A13 / —` | `C15 / —` | `—` | `—`（GTM） | [`pins.xdc#L156-L157`](../../d8/p9/constr/au45n/pins.xdc#L156-L157) |
| `QSFP2` / `PORT 0` | `qsfp_*[1]` | `A16 / —` | `C18 / —` | `—` | `—`（GTM） | [`pins.xdc#L158-L159`](../../d8/p9/constr/au45n/pins.xdc#L158-L159) |
| `QSFP2` / `PORT 0` | `qsfp_*[2]` | `A7 / —` | `C9 / —` | `—` | `—`（GTM） | [`pins.xdc#L160-L161`](../../d8/p9/constr/au45n/pins.xdc#L160-L161) |
| `QSFP2` / `PORT 0` | `qsfp_*[3]` | `A10 / —` | `C12 / —` | `—` | `—`（GTM） | [`pins.xdc#L162-L163`](../../d8/p9/constr/au45n/pins.xdc#L162-L163) |
| `QSFP1` / `PORT 1` | `qsfp_*[4]` | `K4 / K3` | `J7 / J6` | Bank `231` · `MGTYRXP/N0_231`, `MGTYTXP/N0_231` | `GTYE4_CHANNEL_X0Y28` | [`pins.xdc#L170-L171`](../../d8/p9/constr/au45n/pins.xdc#L170-L171), `#L178-L179` |
| `QSFP1` / `PORT 1` | `qsfp_*[5]` | `J2 / J1` | `H5 / H4` | Bank `231` · `MGTYRXP/N1_231`, `MGTYTXP/N1_231` | `GTYE4_CHANNEL_X0Y29` | [`pins.xdc#L172-L173`](../../d8/p9/constr/au45n/pins.xdc#L172-L173), `#L180-L181` |
| `QSFP1` / `PORT 1` | `qsfp_*[6]` | `G2 / G1` | `G7 / G6` | Bank `231` · `MGTYRXP/N2_231`, `MGTYTXP/N2_231` | `GTYE4_CHANNEL_X0Y30` | [`pins.xdc#L174-L175`](../../d8/p9/constr/au45n/pins.xdc#L174-L175), `#L182-L183` |
| `QSFP1` / `PORT 1` | `qsfp_*[7]` | `E2 / E1` | `F5 / F4` | Bank `231` · `MGTYRXP/N3_231`, `MGTYTXP/N3_231` | `GTYE4_CHANNEL_X0Y31` | [`pins.xdc#L176-L177`](../../d8/p9/constr/au45n/pins.xdc#L176-L177), `#L184-L185` |

针对 `PORT 0`（`QSFP2`）的两点补充说明：

- **`GTM_DUAL` 条件重设 `LOC`（`RTL 定义`）**：[`cmac_usplus_0_au45n.tcl`](../../d8/p9/src/cmac_subsystem/vivado_ip/cmac_usplus_0_au45n.tcl#L29-L33) 生成 IP 时默认将 `LANE1..2` 放在 `X0Y0`、`LANE3..4` 放在 `X0Y1`。[`pins.xdc` 第 `48–55` 行](../../d8/p9/constr/au45n/pins.xdc#L48-L55)在网表中查询 `.../i_cmac_usplus_0_gtm/inst/dual0/gtm_dual_inst` 与 `.../dual1/gtm_dual_inst`；**仅当两个实例都被找到时**，先执行 `unplace_cell`，再强制将 `dual0` 重定位到 **`GTM_DUAL_X0Y1`**、`dual1` 重定位到 **`GTM_DUAL_X0Y0`**（与 `G10/G9` 的 `GTM_REFCLK_X0Y1`、`J10/J9` 的 `GTM_REFCLK_X0Y0` 对齐；导出位流前 `bit.tcl` 也会复核这两处 `LOC`）。
- **切勿混用四套通道编号**：排障时须严格区分 ① 顶层 RTL 数组下标（`qsfp_rxp[3:0]` / `gt0..gt3`，0 起算）、② GTM Dual 硬核通道号（`GTM_DUAL_X0Y1` / `X0Y0` 内的 `CH0/CH1`）、③ 光模块与 MPO 光纤通道（`CH1..CH4`，1 起算）以及 ④ RS-FEC 逻辑通道（`FEC lane 0..3`，对齐后由 `stat_rx_rsfec_lane_mapping` 动态指示）。在 `D8S2` 冷启动空闲观测中，当次布线且 `lane_map` 稳定读回 `0xD8` 时，`FEC lane 0` 上的错误符号对应到了 **`QSFP2` 接收 `CH1`**（`实卡观测`，仅代表该版布线与当次对齐映射下的观察结果，换工程或映射字变化时必须重新核对）。

---

## 3. PCIe 通道、参考时钟与复位（88 个显式球位）

### 3.1 三组 PCIe 硬核、参考时钟与复位分配

顶层 `pcie_rxp/n[23:0]` 与 `pcie_txp/n[23:0]` 共 24 条通道拆成三组独立的 `x8`：低 16 条走主机 PCIe x16 金手指（需主板 BIOS 将该槽拆分为 **`x8+x8`**），高 8 条走板内预留的 Arm 连接（详见 [`../pcie/`](../pcie/)）。三组参考时钟在 [`timing.xdc`](../../d8/p9/constr/au45n/timing.xdc#L18-L20) 中均约束为 **`10.000 ns` 周期（100 MHz）**，`pcie_rstn` 设 `set_false_path`：

| 端点角色 | 顶层实例 / QDMA IP | PCIe 硬核 `LOC` | 顶层通道切片 | GTY 通道映射规律 | 参考时钟球位（`P / N`，`IN`）与 `SITE` | `PERST#` 复位球位（`IN`）与 `SITE` |
|---|---|---|---|---|---|---|
| 主机端点 0（`PORT 0` ↔ `QSFP2`） | `cmac_port[0].ep` / `d8_host0` | `PCIE4CE4_X0Y1` | `pcie_*[7:0]`（插槽 `0..7`） | `n=0..7` → `GTYE4_CHANNEL_X0Y(15−n)` | `pcie_refclk_p/n[0]`：`AF8 / AF7`<br>Bank `227`（板级 `REFCLK1`）· `GTYE4_COMMON_X0Y3` | `pcie_rstn[0]`：`AK18`（`LVCMOS18`）<br>Bank `65` · `IOB_X0Y103`（**两端点共用**） |
| 主机端点 1（`PORT 1` ↔ `QSFP1`） | `cmac_port[1].ep` / `d8_host1` | `PCIE4CE4_X0Y0` | `pcie_*[15:8]`（插槽 `8..15`） | `n=8..15` → `GTYE4_CHANNEL_X0Y(15−n)` | `pcie_refclk_p/n[1]`：`AL10 / AL9`<br>Bank `225`（板级 `REFCLK0`）· `GTYE4_COMMON_X0Y1` | 同上（经顶层 `IBUF slot_reset` 共用 `AK18`） |
| 板内 Arm（预留，不占插槽） | `arm_inst` / `qdma_no_sriov_1` | `PCIE4CE4_X0Y2` | `pcie_*[23:16]`（板内 `0..7`） | `n=16..23` → `GTYE4_CHANNEL_X0Y(n)` | `pcie_refclk_p/n[2]`：`AC10 / AC9`<br>Bank `228` · `GTYE4_COMMON_X0Y4` | `pcie_rstn[1]`：`AJ17`（`LVCMOS18`）<br>Bank `65` · `IOB_X0Y100`（独立 `IBUF`） |

查 IP 脚本时，`CONFIG.pcie_blk_locn` 用 `PCIE4C_X0Y*`。查[实现网表](../../d8/dual_x8/phy/review.tcl#L148-L151)时，读的是 `PCIE4CE4` 原语的 `LOC`，上表沿用这个写法。两边的 Y 编号一致，主机端点 0、端点 1、Arm 依次为 1、0、2。

- **独立 `PF0` / `QID 0` 与速率状态**：两个主机端点各自仅启用 1 个物理功能 `PF0`（`10EE:9048`，关闭 FLR，16 MiB 64 位 `BAR2`，512 bit @ 250 MHz AXI-Stream），队列均从本地 `QID 0` 起编，主机驱动必须先区分 PCIe 设备实例再操作队列。IP 声明上限为 **双路 Gen4 x8**（`16.0 GT/s`，`RTL 定义`）；当前测试主机在开启 BIOS `x8+x8` 拆分后枚举为 **双路 Gen3 x8**（`实卡观测`）；双路 Gen4 x8 实际协商属 **`待确认`**。
- [Arm 桥接逻辑](../../d8/p9/src/d8_arm.sv#L27-L51)通过 AXI-Lite 返回固定标识。H2C 的 ready 和 C2H 的 valid 都接低，Arm 业务通路还没开发。
- **88 项 PCIe 物理管脚自动核对**：构建阶段的 [`d8/dual_x8/phy/verify.py`](../../d8/dual_x8/phy/verify.py#L102-L139)（`verify_board`）提取 `pins.xdc` 中全部 `pcie_*` 球位并与 `pin_map.txt` 及 `timing.xdc` 交叉校验，总数 **`88 = 64 + 16 + 6 + 2`**（主机槽 16 路收发 P/N 共 `64` + Arm 8 路收发 P 共 `16` + 3 对参考时钟 P/N 共 `6` + 2 根 `PERST#` 复位；链接或布线后另由 [`review.tcl`](../../d8/dual_x8/phy/review.tcl#L228-L254) 在网表内复核连通性）。
  - 参考时钟与复位行号：`pcie_refclk_n/p[0]` 见 [`pins.xdc#L22-L23`](../../d8/p9/constr/au45n/pins.xdc#L22-L23)；`pcie_refclk_n/p[1]` 见 [`#L25-L26`](../../d8/p9/constr/au45n/pins.xdc#L25-L26)；`pcie_rstn[0]`（`IO_T3U_N12_PERSTN0_65`）见 [`#L29-L30`](../../d8/p9/constr/au45n/pins.xdc#L29-L30)；`pcie_rstn[1]`（`IO_L23N_T3U_N9_PERSTN1_I2C_SDA_65`）见 [`#L189-L190`](../../d8/p9/constr/au45n/pins.xdc#L189-L190)；`pcie_refclk_n/p[2]` 见 [`#L192-L193`](../../d8/p9/constr/au45n/pins.xdc#L192-L193)。

### 3.2 主机端点 0 数据通道 · 插槽 Lanes `0..7`（`PCIE4CE4_X0Y1`，32 个球位）

顶层 `n = 0..7` 按倒序映射到 `GTYE4_CHANNEL_X0Y(15 − n)`（`X0Y15` 递减至 `X0Y8`）：

| 顶层下标 `n` | RX 输入球位（`P / N`） | TX 输出球位（`P / N`） | Bank 与封装通道编号 | 片内 `SITE` | `pins.xdc` 行号（RX / TX） |
|---:|---|---|---|---|---|
| `pcie_*[0]` | `AF4 / AF3` | `AD8 / AD7` | Bank `227` · `MGTYRX*/TX*3_227` | `GTYE4_CHANNEL_X0Y15` | `#L63,#L62` / `#L95,#L94` |
| `pcie_*[1]` | `AG2 / AG1` | `AE6 / AE5` | Bank `227` · `MGTYRX*/TX*2_227` | `GTYE4_CHANNEL_X0Y14` | `#L77,#L76` / `#L109,#L108` |
| `pcie_*[2]` | `AJ2 / AJ1` | `AG6 / AG5` | Bank `227` · `MGTYRX*/TX*1_227` | `GTYE4_CHANNEL_X0Y13` | `#L79,#L78` / `#L111,#L110` |
| `pcie_*[3]` | `AK4 / AK3` | `AH4 / AH3` | Bank `227` · `MGTYRX*/TX*0_227` | `GTYE4_CHANNEL_X0Y12` | `#L81,#L80` / `#L113,#L112` |
| `pcie_*[4]` | `AL2 / AL1` | `AJ6 / AJ5` | Bank `226` · `MGTYRX*/TX*3_226` | `GTYE4_CHANNEL_X0Y11` | `#L83,#L82` / `#L115,#L114` |
| `pcie_*[5]` | `AM4 / AM3` | `AL6 / AL5` | Bank `226` · `MGTYRX*/TX*2_226` | `GTYE4_CHANNEL_X0Y10` | `#L85,#L84` / `#L117,#L116` |
| `pcie_*[6]` | `AN2 / AN1` | `AN6 / AN5` | Bank `226` · `MGTYRX*/TX*1_226` | `GTYE4_CHANNEL_X0Y9` | `#L87,#L86` / `#L119,#L118` |
| `pcie_*[7]` | `AR2 / AR1` | `AP4 / AP3` | Bank `226` · `MGTYRX*/TX*0_226` | `GTYE4_CHANNEL_X0Y8` | `#L89,#L88` / `#L121,#L120` |

### 3.3 主机端点 1 数据通道 · 插槽 Lanes `8..15`（`PCIE4CE4_X0Y0`，32 个球位）

顶层 `n = 8..15` 继续按 `GTYE4_CHANNEL_X0Y(15 − n)` 映射到 `X0Y7` 至 `X0Y0`（注意 `pins.xdc` 原文将下标 `10..15` 排在 `1..9` 之前，下表按逻辑下标升序整理并保留原始行号）：

| 顶层下标 `n` | RX 输入球位（`P / N`） | TX 输出球位（`P / N`） | Bank 与封装通道编号 | 片内 `SITE` | `pins.xdc` 行号（RX / TX） |
|---:|---|---|---|---|---|
| `pcie_*[8]` | `AT4 / AT3` | `AP8 / AP7` | Bank `225` · `MGTYRX*/TX*3_225` | `GTYE4_CHANNEL_X0Y7` | `#L91,#L90` / `#L123,#L122` |
| `pcie_*[9]` | `AU6 / AU5` | `AR6 / AR5` | Bank `225` · `MGTYRX*/TX*2_225` | `GTYE4_CHANNEL_X0Y6` | `#L93,#L92` / `#L125,#L124` |
| `pcie_*[10]` | `AT8 / AT7` | `AR10 / AR9` | Bank `225` · `MGTYRX*/TX*1_225` | `GTYE4_CHANNEL_X0Y5` | `#L65,#L64` / `#L97,#L96` |
| `pcie_*[11]` | `AU10 / AU9` | `AT12 / AT11` | Bank `225` · `MGTYRX*/TX*0_225` | `GTYE4_CHANNEL_X0Y4` | `#L67,#L66` / `#L99,#L98` |
| `pcie_*[12]` | `AU14 / AU13` | `AR14 / AR13` | Bank `224` · `MGTYRX*/TX*3_224` | `GTYE4_CHANNEL_X0Y3` | `#L69,#L68` / `#L101,#L100` |
| `pcie_*[13]` | `AT16 / AT15` | `AR18 / AR17` | Bank `224` · `MGTYRX*/TX*2_224` | `GTYE4_CHANNEL_X0Y2` | `#L71,#L70` / `#L103,#L102` |
| `pcie_*[14]` | `AU18 / AU17` | `AT20 / AT19` | Bank `224` · `MGTYRX*/TX*1_224` | `GTYE4_CHANNEL_X0Y1` | `#L73,#L72` / `#L105,#L104` |
| `pcie_*[15]` | `AU22 / AU21` | `AR22 / AR21` | Bank `224` · `MGTYRX*/TX*0_224` | `GTYE4_CHANNEL_X0Y0` | `#L75,#L74` / `#L107,#L106` |

### 3.4 板内预留 Arm PCIe 数据通道 · Lanes `16..23`（`PCIE4CE4_X0Y2`，16 个显式球位）

与主机插槽的倒序不同，板内 Arm 通道 `n = 16..23` 按正序一一映射到 `GTYE4_CHANNEL_X0Y(n)`（`X0Y16` 至 `X0Y23`；IP 关闭子层 GT `LOC` 约束，`pins.xdc` 仅显式约束 `P` 端球位）：

| 顶层下标 `n` | RX 输入球位（`P / N`） | TX 输出球位（`P / N`） | Bank 与 `P` 端封装功能 | 片内 `SITE` | `pins.xdc` 行号（RXP / TXP） |
|---:|---|---|---|---|---|
| `pcie_*[16]` | `AE2 / —` | `AD4 / —` | Bank `228` · `MGTYRXP0_228`, `MGTYTXP0_228` | `GTYE4_CHANNEL_X0Y16` | `#L196` / `#L197` |
| `pcie_*[17]` | `AC2 / —` | `AC6 / —` | Bank `228` · `MGTYRXP1_228`, `MGTYTXP1_228` | `GTYE4_CHANNEL_X0Y17` | `#L198` / `#L199` |
| `pcie_*[18]` | `AB4 / —` | `AB8 / —` | Bank `228` · `MGTYRXP2_228`, `MGTYTXP2_228` | `GTYE4_CHANNEL_X0Y18` | `#L200` / `#L201` |
| `pcie_*[19]` | `AA2 / —` | `AA6 / —` | Bank `228` · `MGTYRXP3_228`, `MGTYTXP3_228` | `GTYE4_CHANNEL_X0Y19` | `#L202` / `#L203` |
| `pcie_*[20]` | `Y4 / —` | `Y8 / —` | Bank `229` · `MGTYRXP0_229`, `MGTYTXP0_229` | `GTYE4_CHANNEL_X0Y20` | `#L204` / `#L205` |
| `pcie_*[21]` | `W2 / —` | `W6 / —` | Bank `229` · `MGTYRXP1_229`, `MGTYTXP1_229` | `GTYE4_CHANNEL_X0Y21` | `#L206` / `#L207` |
| `pcie_*[22]` | `V4 / —` | `U7 / —` | Bank `229` · `MGTYRXP2_229`, `MGTYTXP2_229` | `GTYE4_CHANNEL_X0Y22` | `#L208` / `#L209` |
| `pcie_*[23]` | `U2 / —` | `R7 / —` | Bank `229` · `MGTYRXP3_229`, `MGTYTXP3_229` | `GTYE4_CHANNEL_X0Y23` | `#L210` / `#L211` |

---

## 4. 系统时钟与板管（CMS）卫星接口（6 个显式球位）

这 6 个引脚均不在 `pin_map.txt` 覆盖范围内，表中仅列出 XDC 显式属性：

| 顶层信号 | 球位 | FPGA 方向 | 电气标准与驱动 | 时钟约束 / 工程用途 | 约束文件与行号 |
|---|---|---|---|---|---|
| `sysclk_300_p / sysclk_300_n` | `AK23 / AL23` | `IN` | `LVDS` | `create_clock -name n6_sysclk -period 3.333`（300 MHz）；经 `MMCME4_BASE`（`×5 / ÷12`）生成独立 `125 MHz` 板级与 SysMon 时钟 | [`n6_clock.xdc#L1-L3`](../../d8/p9/constr/au45n/n6_clock.xdc#L1-L3) |
| `satellite_gpio[0]` | `AM17` | `IN` | `LVCMOS18` | 板管卫星 GPIO 输入 0（无主机复位路径） | [`pins.xdc#L214`](../../d8/p9/constr/au45n/pins.xdc#L214) |
| `satellite_gpio[1]` | `AL18` | `IN` | `LVCMOS18` | 板管卫星 GPIO 输入 1（无主机复位路径） | [`pins.xdc#L215`](../../d8/p9/constr/au45n/pins.xdc#L215) |
| `satellite_uart_0_rxd` | `AK21` | `IN` | `LVCMOS18` | 板管卫星串口接收（FPGA 收板管回包，`115200 8E1`） | [`pins.xdc#L217`](../../d8/p9/constr/au45n/pins.xdc#L217) |
| `satellite_uart_0_txd` | `AJ21` | `OUT` | `LVCMOS18`, `DRIVE 4` | 板管卫星串口发送（FPGA 向板管发请求，`115200 8E1`） | [`pins.xdc#L218`](../../d8/p9/constr/au45n/pins.xdc#L218) |

二次开发板管逻辑时注意以下两点：

- **两根 satellite GPIO 都是输入。** D8S1 至 D8S4 将 AM17、AL18 两路信号打两拍同步到 50 MHz 域。它们不直连模块的 `LPMode`。要查笼位状态，FPGA 经 AJ21 发串口请求，从 AK21 收板管应答。D8S2 起初始化逻辑也走这条串口撤销低功耗请求。
- [D8](../../d8/p9/src/d8_management.sv) 用原 CMS 封装。[D8S1](../../d8s1/src/d8_management.sv) 上电静默，GPR1 只允许发五种预置读请求。[D8S2](../../d8s2/src/d8_management.sv) 和 [D8S3/D8S4](../../d8s3/src/d8_management.sv) 用 `s2_init` 上电初始化，GPR2 只供读回。两套主机 QDMA 都不控制板管串口复位。
