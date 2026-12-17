# D9 Packet Fabric · Under development

This snapshot covers the SW9 offline experiment only. We regenerated the project from the public inputs and compared model and component parameters for all three QDMAs and both CMACs. The full route results come from the original SW9 run.

[中文](README.md) · [D8S4 hardware baseline](../d8s4/README_EN.md) · [Log](../docs/development/README_EN.md#d9-switch) · [Notices](../NOTICE.md)

The [switch](src/utility/d9_switch.sv) shares CMAC1's clock. Two independent host endpoints each expose PF0 and default to direct mode. The onboard Arm endpoint exposes two PFs. All three IP blocks advertise up to Gen4 x8. Negotiated speeds require separate measurements. The [interlock](src/n6_board.sv) requires idle host paths for switch experiments. Concurrent mirroring to Arm, DDR spill buffering and host PF1 management are outside this snapshot.

## Build

Start at the repository root with Python 3.11+, Vivado 2026.2, XCU26 support and the appropriate IP licenses. Use a fresh, short ASCII path without spaces. The first command fetches two [pinned upstream inputs](../NOTICE.md). Append `--upstream D:/onic` to use a local copy.

~~~powershell
python -B d9/build.py D:/pf --until project
python -B d9/build.py D:/pf --start synth --until route
python -B d9/build.py D:/pf --start audit
python -B d9/build.py D:/pf --start review --until review
~~~

The [overlay](overlay.json) removes the old Arm wrapper, replaces seven D8S4 files and adds six. The builder verifies all 105 inputs and writes their hashes to `D:/pf/sw9/manifest.json`. No prior checkpoint is required. Use `--until prepare` for sources alone or `python -B d9/test_build.py` for the Python tests.

## Review

Reopening the original SW9 routed checkpoint confirmed 552,600 routed nets, +0.013 ns WNS, +0.010 ns WHS, 0.000 ns WPWS and +0.852 ns minimum bus skew slack. This is a single implementation. Placement and results may vary.

The independent review checks reports from both processes and the checkpoint digest. It returns **2** on the original build. Two CMAC0 physical overrides, one unmatched AXI-Lite converter constraint, three TIMING-7 entries, 14 CDC-10 and six CDC-11 destinations remain open. Check Arm reset distribution and five input and one output delay findings. The flow stops at reports. SW9 has no board qualification or bitstream export here.

## Small frames

Run [XSim](bench/perf_tb.sv) on Windows after synthesis. Replace the stage argument with a synthesized D8S4 `p13` directory for comparison.

~~~powershell
python -B d9/bench/run.py D:/pf/sw9 --bin C:/AMDDesignTools/2026.2/Vivado/bin --out D:/pf/sim
~~~

The bench exercises one host RTL endpoint including buffers, clock crossings and C2H ECC with an ideal QDMA interface and synthetic MAC traffic. It excludes PCIe transactions, hard IP scheduling, the D9 switch and Windows. [P13](bench/p13.txt) and [SW9](bench/sw9.txt) gave identical drop counts at 100 Gb/s pacing. Length L excludes FCS. Demand is `12500 / (L + 24)` Mpps against a bubble-free ceiling of `250 / ceil(L / 64)` Mpps.

| AXIS bytes | Required Mpps | Sent | Completed | Dropped | Peak RAM beats |
|---:|---:|---:|---:|---:|---:|
|65|140.449|4,096|3,902|194|512|
|75|126.263|30,000|29,957|43|512|
|76|125.000|4,096|4,096|0|2|

The two beats needed for 65–75 B cap wire rates at 89–99 Gb/s. Each finite run starts empty and drains at the end. Long-term loss fractions will differ. C2H accepts 60 B, the minimum 64 B Ethernet frame after FCS stripping. H2C accepts 64–1518 B. The bench checks that a 60 B transmit request faults the endpoint.
