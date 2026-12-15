# Dual 100GbE experiments

The forward path stores a complete frame before forwarding it across clock domains. The optical test engine generates and checks traffic independently of PCIe. Both testbenches run offline.

在已加载 Vivado 工具环境的终端中，从仓库根目录执行以下命令。需要 Python 3、Git 和 XSim。本地复测使用 Vivado 2026.2。

~~~sh
git clone https://github.com/fpganinja/taxi.git ../taxi
git -C ../taxi checkout --detach cc70b270b910d369ab1ad7b3855e76399fd461f1
python optics/test.py ../taxi
~~~

| Testbench | Coverage | Success |
|---|---|---|
| tb_forward | 60–9214 byte samples, stalls, corrupt frames, partial reset, saturation | ALL_TESTS_PASSED |
| tb_optical_test | Frame generation, corruption detection and loss of link | OPTICAL_TEST_SIM_PASSED |

脚本在临时目录中运行。若存在 C3、D8 源文件，也会检查它们的语法。仿真只展开上表中的两个顶层，无需板卡。

12 月 13 日 OPT2 的 PMA 内回环通过，但 OM4 外部直连未取得块锁定。后续 D8 在不同初始化条件下完成了外部直连长测。仿真通过本身无法证明光模块已经就绪。
