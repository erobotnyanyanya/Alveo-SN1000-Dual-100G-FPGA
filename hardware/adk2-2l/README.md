# SN1000 双层调试转接板 · SmartLynq 直连制板与装配说明

<a id="english"></a>**[English →](README_EN.md)** · [项目首页](../../README.md) · [开发日志](../../docs/development/) · **[下载制板 ZIP](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)** · [查看 BOM](BOM.csv) · [下载 BOM](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/BOM.csv)

> [!IMPORTANT]
> **J1 的 Samtec 连接器左右两侧各有一个固定脚，两个都要剪掉，否则插不上。** 只剪两端的机械固定脚，别动中间两排共 60 个电气触点。先断电试装，核对插合深度和方向，再从卡上取下连接器焊接。

这块无源小板把 Alveo SN1000 板边的调试金手指引到 SmartLynq 的 14 针 JTAG 接口。原四层 ADK2 转接板改成双层后，J1 到 J3 的 60 条连接全部保留，J2 换成了带防呆外壳的直立排针。**只接 SmartLynq 时，焊 J1、J2、JP1，插上短路帽，J3 留空。**

> 2026-11-15 版只做过静态几何尺寸和网络连通性检查，尚未完成板厂 DFM 审核、实物试插或 JTAG 下载验证。

## 1. 裸板打样下单

1. [下载 Gerber 压缩包](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA/raw/refs/heads/main/hardware/adk2-2l/ADK2-SmartLynq-2L-Gerber.zip)，不用解压。只上传这一份 ZIP，别上传整个仓库。
2. 打开 [PCBWay 快速下单](https://www.pcbway.com/QuickOrderOnline.aspx) 或 [JLCPCB 在线报价](https://cart.jlcpcb.com/)，把 ZIP 拖进去。国内嘉立创下单也用这份文件。
3. 选普通双层单板。预览中核对异形板框、钻孔和顶层焊盘，再确认数量和工艺。

| 项目 | 参数 |
|---|---|
| 外形 | 包络 50.80 × 35.56 mm，沿 `Gerber_BoardOutlineLayer.GKO` 的异形轮廓铣边 |
| 图层 | 双层铜箔 GTL/GBL、双面阻焊 GTS/GBS、双面丝印 GTO/GBO、顶层锡膏 GTP |
| 首板建议 | FR-4，1.6 mm，外层 1 oz，沉金。板厚和表面处理可按实际装配调整 |
| 插件孔 | `Drill_PTH_Through.DRL` 包含 J2 的 14 个 Ø0.90 mm 孔和 JP1 的 2 个 Ø1.00 mm 孔 |
| 过孔 | `Drill_PTH_Through_Via.DRL`，Ø0.305 mm |

### CAM 预览里放大看 J1 两端的五处非金属孔

[制板 ZIP](ADK2-SmartLynq-2L-Gerber.zip) 根目录平铺了 [Gerber/](Gerber/) 下全部 11 个文件。**插件孔、过孔和非金属孔三份 DRL 都要导入。** [非金属孔文件](Gerber/Drill_NPTH_Through.DRL) 里有四处用了 G85 槽孔指令。

| 刀径 | 数量 | 钻孔文件中的写法 |
|---|---:|---|
| Ø0.750 mm | 2 | G85 起点和终点重合 |
| Ø0.831 mm | 2 | G85 行程分别为 0.005 和 0.006 mm |
| Ø1.270 mm | 1 | 普通圆孔 |

如果预览里少了孔、孔位跑偏或出现长槽，先请板厂按原始钻孔坐标复核，再确认生产。J2 改线区的线宽和间距均为 0.20 mm，整板最小值仍需板厂做 DFM 检查。

## 2. 单板 BOM 与手焊装配

| 位号 | 数量 | 采购规格 | 装配要点 |
|---|---:|---|---|
| J1 | 1 | [Samtec MEC5-030-01-L-DV-W1-K-TR](https://www.samtec.com/products/mec5-030-01-l-dv-w1-k-tr)，0.50 mm，2×30 触点立式金手指插槽 | 顶贴，两侧固定脚都剪掉 |
| J2 | 1 | [Molex 87831-1420](https://www.molex.com/en-us/products/part-detail/0878311420)，订货号 0878311420 | 顶层直插，直立带壳，2×7，间距 2.00 mm，无定位柱 |
| JP1 | 1 | 1×2 直插排针，间距 2.54 mm | 装顶面 |
| JP1 短路帽 | 1 | 2.54 mm 可拆短路帽 | 直连时戴上，接官方 ADK2 前取下 |
| J3 | 0 | 60 针、0.50 mm 排线座焊盘 | 直连不装，配套连接器、排线和触点朝向尚未核实 |

[BOM](BOM.csv) 按手焊一块直连板列料。两处通孔件、可拆短路帽和 J1 剪脚都需要人工处理。没有贴片坐标文件。

## 3. J2 针脚、跳线和接线顺序

把板子正面朝上，**J1 在上方，J2 在右侧**。J2 的防呆缺口朝左，**左上角方形焊盘为 1 脚，右上角为 2 脚**。下表从上往下读。替代件要同时核对缺口和实际触点排列。

| 左列奇数脚 | 信号 | 右列偶数脚 | 信号 |
|---:|---|---:|---|
| 1 | 空 | 2 | VREF |
| 3 | GND | 4 | TMS |
| 5 | GND | 6 | TCK |
| 7 | GND | 8 | TDO |
| 9 | GND | 10 | TDI |
| 11 | GND | 12 | 空 |
| 13 | PGND 悬空 | 14 | SRST 悬空 |

**插拔排线、插拔 J1 或调整 JP1 前，先让主机和 SN1000 完全断电。**

- 直连 SmartLynq 时，JP1 戴帽，把金手指 A30 接地。裸板上 JP1 两脚默认断开。J2 第 2 脚 VREF 取自目标卡的 JTAG 参考电压。
- 用 14 针、2.00 mm 间距排线把 SmartLynq 接到 J2，再把 J1 插到 SN1000 板边金手指上。确认插合到位后再上电。
- 改接官方 ADK2 前，**先摘掉 JP1 短路帽**。J3 还需要匹配官方线束的连接器与转接结构，普通裸端 FFC 不能直接替代官方线缆。

## 文件与许可

本目录提供双层改版的 Gerber、钻孔文件和单板 BOM，不含原理图。原版图图形的权利归原权利人所有，制板文件不在仓库软件和 RTL 的许可范围内，详见 [NOTICE](../../NOTICE.md)。
