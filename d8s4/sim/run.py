"""Run D8S4 tests without host software or hardware."""
import argparse
from hashlib import sha256
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import prepare

PASS = {
    "fsm": ["D8S4_FSM_PASS"],
    "ports": ["D8S4_GATES_PASS", "D8S4_QSTS_PASS", "D8S4_NEGATIVE_PASS", "D8_PATH_PASS"],
    "wire": ["D8S4_WIRE_FIRST_PASS", "D8S4_WIRE_DRAIN_PASS"],
}


def frame(port, index):
    # Synthetic locally administered Ethernet addresses and a test EtherType.
    header = bytes([2, 0, 0, 0, 0, 1-port, 2, 0, 0, 0, 0, port, 0x88, 0xb5])
    data = header + index.to_bytes(2, "big") + bytes((i+index+port) % 256 for i in range(48))
    return data[::-1].hex()


def check_pair(port, index, data, cmpt):
    # QID 0, before QDMA inserts the color bit.
    if data.lower() != frame(1-port, index) or cmpt.lower() != f"{index:04x}004000000000":
        raise ValueError(f"port {port}, frame {index}: payload or completion mismatch")


def vectors(work):
    for port in range(2):
        (work / f"tx{port}.hex").write_text("".join(frame(port, i)+"\n" for i in range(1, 256)))
    subprocess.run([sys.executable, "-B", HERE/"wire.py"], cwd=work, check=True)


def compare(work):
    for p in range(2):
        rx, cp = [(work/f"{name}{p}.hex").read_text().splitlines() for name in ("rx", "cp")]
        if len(rx) != 255 or len(cp) != 255:
            raise ValueError(f"Incomplete or extra captures on port {p}")
        for i, (data, cmpt) in enumerate(zip(rx, cp), 1):
            check_pair(p, i, data, cmpt)


def marker():
    text = (prepare.ROOT/"src/utility/d8_c2h.sv").read_text()
    start = text.index("module d8_marker #")
    return text[start:text.index("endmodule", start)] + "endmodule\n"


def offline():
    spec = prepare.manifest()
    for name, digest in spec["sha256"].items():
        if name in prepare.EXTERNAL:
            continue
        base = prepare.ROOT if name in spec["changed"] else (
            prepare.S3 if name in spec["inherited"] else prepare.BASE)
        if sha256((base/name).read_bytes()).hexdigest() != digest:
            raise ValueError(name)
    marker()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        vectors(work)
        for p in range(2):
            shutil.copyfile(work/f"tx{1-p}.hex", work/f"rx{p}.hex")
            with (work/f"cp{p}.hex").open("w") as f:
                for i in range(1, 256):
                    value = (i << 48) | (64 << 32)
                    f.write(f"{value:016x}\n")
                    for data, bad in [(frame(p, i), value), (frame(1-p, i), value ^ (1 << 32)),
                                      (frame(1-p, i), value ^ (1 << 48))]:
                        try:
                            check_pair(p, i, data, f"{bad:016x}")
                        except ValueError:
                            continue
                        raise ValueError("Accepted a corrupt test vector")
        compare(work)
    print("Source hashes and synthetic vectors OK. No XSim run.")


def simulate(case, stage, work, home):
    work.mkdir(parents=True, exist_ok=False)

    def tool(name, *args):
        exe = home/"bin"/(name + (".bat" if os.name == "nt" else ""))
        subprocess.run([exe, *args], cwd=work, check=True)

    if case == "fsm":
        (work/"marker.sv").write_text(marker())
        tool("xvlog", "-sv", "marker.sv", HERE/"fsm.sv")
        tool("xelab", "-mt", "2", "d8_marker_tb", "-s", "test")
    else:
        import validate
        validate.sources(stage)
        subprocess.run([sys.executable, "-B", HERE/"stubs.py", stage, work], cwd=work, check=True)
        if case == "wire":
            vectors(work)
        src = stage/"src"
        u, c, a = src/"utility", src/"cmac_subsystem", src/"packet_adapter"
        ip = stage/"build/au45n/vivado_ip"
        ecc = ip/"qdma_subsystem_c2h_ecc"
        rtl = [u/"generic_reset.sv", c/"n6_monitor.sv", c/"cmac_subsystem_address_map.v",
               u/"axi_stream_register_slice.sv", u/"axi_stream_packet_fifo.sv",
               u/"axi_stream_packet_buffer.sv", u/"axi_stream_size_counter.sv",
               u/"level_trigger_cdc.sv", u/"axi_lite_slave.sv", u/"axi_lite_register.sv",
               a/"packet_adapter_register.v", a/"packet_adapter_tx.sv", a/"packet_adapter_rx.sv",
               a/"n6_rx_limit.sv", a/"packet_adapter.sv", u/"d8_path_epoch.sv",
               u/"d8_c2h.sv", u/"d8_qdma.sv", u/"d8_endpoint.sv", work/"qdma_models.sv",
               work/"cross.sv" if case == "wire" else HERE/"tb.sv"]
        models = [ip/f"{name}/{name}_sim_netlist.v" for name in
                  ("qdma_subsystem_axi_cdc", "cmac_subsystem_axi_crossbar")]
        for i, model in enumerate(models):
            if not model.is_file():
                # Some IP builds leave only the OOC synthesis checkpoint.
                dcp = model.parent/(model.parent.name+".dcp")
                if not dcp.is_file():
                    raise FileNotFoundError(dcp)
                models[i] = work/model.name
                tool("vivado", "-mode", "batch", "-nojournal", "-log", f"model{i}.log",
                     "-source", HERE/"model.tcl", "-tclargs", dcp, models[i])
        models += [ecc/"hdl/ecc_v2_0_sim_rfs.v", ecc/"synth/qdma_subsystem_c2h_ecc.v",
                   u/"crc32.v"]
        for path in rtl + models:
            if not path.is_file():
                raise FileNotFoundError(path)
        tool("xvlog", "-sv", "-i", src, *rtl)
        tool("xvlog", *models)
        tool("xelab", "-mt", "2", "-L", "xpm", "-L", "unisims_ver", "-L", "secureip",
             "d8_tb", "glbl", "-s", "test")
    tool("xsim", "test", "-runall", "-log", "result.log")
    log = (work/"result.log").read_text(errors="replace")
    if re.search(r"^(ERROR|Fatal|FATAL|Error:|Warning:|WARNING:.*XPM)", log, re.M):
        raise RuntimeError(f"Review {work}/result.log")
    for label in PASS[case]:
        if not re.search("^"+label+r"\b", log, re.M):
            raise RuntimeError("Missing "+label)
    if case == "wire":
        compare(work)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("case", choices=["check", "all", *PASS])
    cli.add_argument("--build", type=Path, default=Path("out"))
    cli.add_argument("--work", type=Path, default=Path("out/s4_sim"))
    cli.add_argument("--vivado", type=Path, default=os.getenv("XILINX_VIVADO"))
    args = cli.parse_args()
    offline()
    if args.case != "check":
        home = args.vivado
        if not home and shutil.which("xvlog"):
            home = Path(shutil.which("xvlog")).parent.parent
        if not home:
            cli.error("Set --vivado to the installation directory containing bin and data")
        for case in PASS if args.case == "all" else [args.case]:
            simulate(case, args.build.resolve()/"p13", args.work.resolve()/case, home.resolve())
