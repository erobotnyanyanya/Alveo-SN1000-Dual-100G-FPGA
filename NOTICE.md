# 来源与许可 · Sources and licensing

D8 incorporates an adapted [Xilinx OpenNIC Shell](https://github.com/Xilinx/open-nic-shell/tree/940907fc99fc8d73dbea0028b3a23095a660a42a). The P9 snapshot changes the top level, host endpoints, Arm bridge, CMAC integration, queue selection, clocking, resets, management, constraints and IP configuration for this board. Original notices remain in the files. See [Apache-2.0](LICENSES/Apache-2.0.txt) for the Apache-licensed components, including this project's host and C3 code and original D8 additions except where otherwise marked.

## 上游输入 · External inputs

[Packet Fabric SW9](d9/) builds on the same D8S4 source tree. Its overlay changes the shell, CMAC clocking, packet adapters and endpoint integration and adds an experimental frame switch and Arm datapath. The D8 notices and file-specific exceptions also apply to inherited files. Original SW9 additions use Apache-2.0 unless marked otherwise.

The build fetches only the following two unchanged files from the revision above. Review their upstream notices. Their contents are checked against [manifest.json](d8/p9/manifest.json) before staging. They are absent from this Git history.

- [cms_subsystem.sv](https://github.com/Xilinx/open-nic-shell/blob/940907fc99fc8d73dbea0028b3a23095a660a42a/src/system_config/cms_subsystem.sv)
- [qdma_subsystem_c2h_ecc.tcl](https://github.com/Xilinx/open-nic-shell/blob/940907fc99fc8d73dbea0028b3a23095a660a42a/src/qdma_subsystem/vivado_ip/qdma_subsystem_c2h_ecc.tcl)

离线构建时，可以事先在联网机器准备固定版本的上游目录，保留原始换行符。将该目录带到构建机并指定 --upstream。Vivado 和其生成的 IP 由使用者自行提供。

For offline builds, prepare the pinned checkout on a connected machine, preserve file bytes, and transfer the checkout to the build machine. Supply Vivado and the appropriate IP entitlements separately.

~~~powershell
git -c core.autocrlf=false clone https://github.com/Xilinx/open-nic-shell.git D:/onic
git -C D:/onic -c core.autocrlf=false checkout --detach 940907fc99fc8d73dbea0028b3a23095a660a42a
python d8/build.py D:/d8offline --upstream D:/onic
~~~

## 文件例外 · File-specific notices

- [Taxi](https://github.com/fpganinja/taxi/tree/cc70b270b910d369ab1ad7b3855e76399fd461f1) supplies the synchronization modules and their timing scripts. These files, the D8 optical test engine, and the optics directory use [CERN-OHL-S-2.0](LICENSES/CERN-OHL-S-2.0.txt). Source location for these adaptations is [this repository](https://github.com/erobotnyanyanya/Alveo-SN1000-Dual-100G-FPGA).
- [taxi_axis_if.sv](d8/p9/src/taxi_axis_if.sv) uses [MIT](LICENSES/MIT.txt). [crc32.v](d8/p9/src/utility/crc32.v) carries the OutputLogic notice and disclaimer.
- The ADK2 fabrication files are a two-layer adaptation of the original artwork. They are outside the software and RTL license grants. Upstream rights remain with their respective owners.
