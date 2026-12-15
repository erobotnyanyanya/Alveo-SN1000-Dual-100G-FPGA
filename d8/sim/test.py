"""Run from a Vivado environment after IP generation. No device access."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile
from replay import verify
from snapshot import READS

here = Path(__file__).resolve().parent
stage = Path(sys.argv[1]).resolve() / "p9"
src = stage / "src"
ip = stage / "build/au45n/vivado_ip"
u = src / "utility"
a = src / "packet_adapter"
c = src / "cmac_subsystem"
ecc = ip / "qdma_subsystem_c2h_ecc"
ext = ".bat" if os.name == "nt" else ""


def tool(name, *params):
    subprocess.run([name + ext, *params], check=True)


with tempfile.TemporaryDirectory(dir=stage) as work:
    old = Path.cwd()
    try:
        os.chdir(work)
        subprocess.run([sys.executable, here / "stubs.py", stage], check=True)
        Path("offsets.hex").write_text("".join(f"{x:08x}\n" for x in READS))
        tool("xvlog", "-sv", "-d", "D8_ABI_P9", "-i", src,
             u / "generic_reset.sv", c / "n6_monitor.sv", c / "cmac_subsystem_address_map.v",
             *(u / (name + ".sv") for name in ("axi_stream_register_slice", "axi_stream_packet_fifo",
                "axi_stream_packet_buffer", "axi_stream_size_counter", "level_trigger_cdc",
                "axi_lite_slave", "axi_lite_register")),
             a / "packet_adapter_register.v", a / "packet_adapter_tx.sv", a / "packet_adapter_rx.sv",
             a / "n6_rx_limit.sv", a / "packet_adapter.sv", u / "d8_path_epoch.sv", u / "d8_c2h.sv",
             u / "d8_qdma.sv", u / "d8_endpoint.sv", "qdma_models.sv", here / "tb.sv")
        tool("xvlog", ip / "qdma_subsystem_axi_cdc/qdma_subsystem_axi_cdc_sim_netlist.v",
             ip / "cmac_subsystem_axi_crossbar/cmac_subsystem_axi_crossbar_sim_netlist.v",
             ecc / "hdl/ecc_v2_0_sim_rfs.v", ecc / "synth/qdma_subsystem_c2h_ecc.v", u / "crc32.v")
        tool("xelab", "-mt", "2", "-L", "xpm", "-L", "unisims_ver", "-L", "secureip",
             "d8_tb", "glbl", "-s", "d8_test")
        tool("xsim", "d8_test", "-runall", "-log", "d8.log")
        for line in Path("d8.log").read_text(errors="replace").splitlines():
            if line.startswith(("ERROR", "Fatal", "FATAL", "Error:", "Warning:")) or (
                    line.startswith("WARNING:") and "XPM" in line):
                raise SystemExit(line)
        verify(READS)
    finally:
        os.chdir(old)
