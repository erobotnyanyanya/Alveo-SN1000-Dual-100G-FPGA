# SN1000 双层调试转接板 · SmartLynq 直连

## [English · SmartLynq Adapter, PCB Ordering and BOM →](README_EN.md)

[项目首页](../../README.md) · **[下载制板 ZIP](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)** · [查看 BOM](BOM.csv) · [下载 BOM](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/BOM.csv)

> [!IMPORTANT]
> **J1 的 Samtec 连接器左右两侧各有一个固定脚，两个都要剪掉，否则插不上。** 只剪两端的机械固定脚，别动中间两排共 60 个电气触点。先断电试装，核对插合深度和方向，再焊接。

这块小板把 SN1000 的调试金手指转到 SmartLynq 的 14 针 JTAG 接口。原四层转接板改成两层，J1 到 J3 的 60 条连接保留。SmartLynq 直连只要装 J1、J2、JP1 和短路帽，J3 空着。

## 裸板下单

1. [下载 Gerber 压缩包](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)，不用解压。只上传这一份 ZIP，别上传整个仓库。
2. 打开 [PCBWay 快速下单](https://www.pcbway.com/QuickOrderOnline.aspx) 或 [JLCPCB 在线报价](https://cart.jlcpcb.com/)，把 ZIP 拖进去。国内嘉立创下单也用这份文件。
3. 选普通双层单板。预览中核对异形板框、钻孔和顶层焊盘，再确认数量和工艺。

| 项目 | 参数 |
|---|---|
| 外形 | 50.80 × 35.56 mm，按 GKO 异形铣边 |
| 层数 | 2 层，双面阻焊、双面丝印，顶层钢网图形 |
| 首板建议 | FR-4，1.6 mm，外层 1 oz，沉金。板厚和表面处理可按实际装配调整 |
| J2 / JP1 | 14 个 Ø0.90 mm 金属化孔 / 2 个 Ø1.00 mm 金属化孔 |
| 过孔 / 非金属孔 | Ø0.305 mm 过孔。J1 附近另有 5 处非金属孔位 |

[制板包](ADK2-SmartLynq-2L-Gerber.zip)根目录放了 [Gerber](Gerber/) 中的全部 11 个文件。三个 DRL 分别是器件孔、过孔和非金属孔。原导出器把部分非金属孔写成零长度或极短的 G85 槽。预览里重点看 J1 两端有没有漏孔、长槽或孔位偏移，异常时先让板厂核对钻孔图。J2 改线区线宽、间距均为 0.20 mm，整板最小值以板厂检查为准。

## 单板用料和装配

| 位号 | 数量 | 采购规格 | 装配要点 |
|---|---:|---|---|
| J1 | 1 | [Samtec MEC5-030-01-L-DV-W1-K-TR](https://www.samtec.com/products/mec5-030-01-l-dv-w1-k-tr)，0.50 mm，双排 60 触点 | 顶贴，两侧固定脚都剪掉 |
| J2 | 1 | [Molex 87831-1420](https://www.molex.com/en-us/products/part-detail/0878311420)，订货号 0878311420 | 直立带壳，2×7，间距 2.00 mm，无定位柱 |
| JP1 | 1 | 1×2 直插排针，间距 2.54 mm | 装顶面 |
| JP1 短路帽 | 1 | 2.54 mm 可拆短路帽 | 直连时戴上，接官方 ADK2 前取下 |
| J3 | 0 | 60 针、0.50 mm 排线座焊盘 | 直连不装 |

[BOM](BOM.csv) 按手焊一块直连板列料。两处通孔件、可拆短路帽和 J1 剪脚都需要人工处理。没有贴片坐标文件。

## 接线和跳线

顶视，J1 在上，J2 在右。J2 左上方焊盘为 1 脚，右上为 2 脚，防呆缺口朝左。按 SmartLynq 线序核对排线，替代件要同时核对缺口和实际触点排列。

| 奇数脚 | 信号 | 偶数脚 | 信号 |
|---:|---|---:|---|
| 1 | 空 | 2 | VREF |
| 3 | GND | 4 | TMS |
| 5 | GND | 6 | TCK |
| 7 | GND | 8 | TDO |
| 9 | GND | 10 | TDI |
| 11 | GND | 12 | 空 |
| 13 | PGND 悬空 | 14 | SRST 悬空 |

VREF 取自目标卡的 JTAG 参考电压。裸板 JP1 默认断开，戴帽后把 A30 接地。整卡断电后再调整排线和跳线。直连顺序为 SmartLynq → 14 针排线 → J2 → J1 → SN1000。接官方 ADK2 前先摘帽，J3 还需要匹配的线缆和转接结构，普通裸端 FFC 不能直接替代官方线缆。

2026-11-15 版做过静态几何和连通性检查，未完成实物插接、下载验证或板厂 DFM。只提供加工文件，上游图形权利归原权利人，本目录不适用仓库的软件许可。
