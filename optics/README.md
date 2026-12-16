# 双口 100GbE 早期整帧转发与离线光测仿真

<a id="english"></a>**[English →](README_EN.md)** · [项目首页](../README.md) · [开发日志](../docs/development/) · [板级排障](../docs/bring-up/) · [D8 基线](../d8/)

早期调双口 100G，先把 PCIe、QDMA 和主机驱动放到一边，单独测两段逻辑。

- [整帧转发器](rtl/sn1000_forward_path.sv)把一个口收到的帧送到另一个口。哪怕最后一拍才报错，也要能把整帧丢掉。
- [光口发包与校验器](rtl/sn1000_optical_test.sv)自己造帧，接收端按对端口号和序号逐位核对。早期版本每轮发 256 帧，每帧 64 字节，一拍发完。后来 [D8](../d8/) 跑一小时长测时，才用上 8,192 字节长帧和 33 位计数器。

## 运行离线仿真

两套测试台都能直接在 XSim 里跑，不用插卡，也不用先生成 CMAC 或 QDMA IP。准备好 Python 3、Git 和 Vivado 环境，确认 `xvlog`、`xelab`、`xsim` 都在 `PATH` 里。之前复测用的是 Vivado 2026.2。在**仓库根目录**执行：

~~~sh
git clone https://github.com/fpganinja/taxi.git ../taxi
git -C ../taxi checkout --detach cc70b270b910d369ab1ad7b3855e76399fd461f1
python optics/test.py ../taxi
~~~

[test.py](test.py) 从指定的 [Taxi](https://github.com/fpganinja/taxi) 目录读取 `taxi_axis_if.sv`、`taxi_sync_reset.sv`、`taxi_sync_signal.sv`、`taxi_axis_async_fifo.sv` 和 `taxi_axis_pad.sv`。脚本在系统临时目录里编译、运行。上面的 `git checkout` 负责固定版本，脚本本身不检查提交号。

| 仿真顶层 | 主要检查 | 通过标志 |
|---|---|---|
| [`tb_forward`](tb/tb_forward.sv) | 四路异步时钟、双向转发、TX 反压、末拍报错、半帧复位、FIFO 满后恢复 | `ALL_TESTS_PASSED` |
| [`tb_optical_test`](tb/tb_optical_test.sv) | 每方向各 256 帧、单比特翻转、发包中途掉链 | `OPTICAL_TEST_SIM_PASSED` |

`xvlog -sv` 还会编译 [C3](../c3/) 目录下的 `*.sv` 和 [D8 工具模块](../d8/p9/src/utility/)里的 `d8_*.sv`（如果存在）。`xelab` 和 `xsim` 只展开、运行表中两个顶层，没测 C3 或 D8 的 PCIe/QDMA 通路。

## 末拍才报错，前面的数据怎么办？

一帧 100 字节的包，第一拍就能送走 64 字节。如果第二拍随 `TLAST` 一起送来的 `tuser` 才报错，已经送进对端 TX 的那 64 字节就收不回来了。

[转发器](rtl/sn1000_forward_path.sv)给每个 RX 口配了 32 KiB 的 `taxi_axis_async_fifo`，打开 `FRAME_FIFO`，收齐整帧才允许对端读。代价是多占缓存，首拍也得等到帧尾才能转发。FIFO 配置为整帧丢弃坏帧、超过缓存容量的帧和写满时放不下的帧。默认 `LOCAL_LOOPBACK=0`，RX 0 送 TX 1，RX 1 送 TX 0。

这里按 CMAC 接收时剥掉 FCS、发送时补回 4 字节 FCS 来设计。TX 出口的 `taxi_axis_pad` 负责把不足 60 字节的帧补到 60 字节。现有测试最短正好 60 字节，没覆盖更短的输入。

### 64 字节一拍，65 字节两拍

[转发测试台](tb/tb_forward.sv)的两个 RX 和两个 TX 各用一路时钟，半周期分别为 1.55、1.57、1.56、1.54 ns。打开周期性反压时，TX 每 7 拍里有 4 拍拉高 `TREADY`。

512 位总线一拍能装 64 字节。64 字节帧首拍就拉高 `TLAST`，`TKEEP` 的 64 位全有效。换成 65 字节，`TLAST` 就要推迟到第二拍，末拍只剩 `TKEEP[0]` 有效。这两个长度放在一起，帧尾或字节掩码差一拍就很容易看出来。

两个方向合起来覆盖 60、64、65、100、1514 和 9214 字节。9214 字节用来测大帧跨多拍缓存，[D8 主机通路](../d8/)的帧长范围仍是 64–1518 字节。

### 反压、丢帧和复位

| 测试台怎么做 | 检查什么 |
|---|---|
| 100 字节帧只在末拍置位 `tuser` | `bad_frames[0]` 加一，对端收不到这帧，后续好帧照常转发 |
| 连送 4 拍不置 `TLAST`，随后复位 | 复位后没有残帧，两边再各发一帧 100 字节都能收到 |
| 拉低 TX 的 `TREADY`，从端口 0 连发 80 帧，每帧 1500 字节 | `overflow > 0` 且 `accepted + overflow == 80`。放开反压后，先前收下的帧按序完整送出，再送一帧 1514 字节也能通过 |

## 发包中途掉链，恢复后会不会接着发？

[光测测试台](tb/tb_optical_test.sv)把两个发包校验器背靠背接起来，共用一个 250 MHz 仿真时钟。先跑 0 → 1，再跑 1 → 0，每次发 256 帧，对端应收到 256 帧好包。

第三轮再跑 0 → 1，发到 `sent == 17` 时翻转 `TDATA[0]`。序号从 0 开始，翻转的是**第 18 帧**。接收端逐位比对后，应该记下 255 帧好包和 1 帧坏包。

最后一轮从端口 0 发包，100 拍后把 `link_ready` 拉低两拍再恢复。发送端每次握手后间隔 31 拍，这时刚好发完 4 帧。链路恢复后再等 8,400 拍，发送计数仍应停在 4，端口 0 的 `tx_link_lost` 和端口 1 的 `rx_link_lost` 都保持置位。

## 上板时，PMA 内回环通了，外部光路没锁

2026 年 12 月 13 日测 OPT2，收发器的 PMA 近端回环通过了。插上 OM4 跳线走外部光路，两个口却都没拿到 PCS 块锁定。

这两套仿真只跑到 MAC 的 AXI-Stream 接口，没接 CMAC、GTY/GTM 或光模块管理逻辑。PMA 内回环也绕开了外部模块和跳线。后来 [D8 一小时长测](../d8/)用的是已初始化的模块，上电条件也变了。光纤重插、换模块和逐通道查纠错的过程见[开发日志](../docs/development/)，供电和 `LPMode` 的检查见[板级排障](../docs/bring-up/)。

## 许可

本目录 RTL 和测试台采用 [CERN-OHL-S-2.0](../LICENSES/CERN-OHL-S-2.0.txt)。外部依赖 [Taxi](https://github.com/fpganinja/taxi) 保留上游版权和许可声明，详见 [NOTICE](../NOTICE.md)。
