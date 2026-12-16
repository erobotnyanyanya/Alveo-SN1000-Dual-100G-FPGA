"""Offline XSim tests for the D8S3 overlay. Run from any directory."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from check import trial

SIM = Path(__file__).resolve().parent
ROOT = SIM.parent
BASE = ROOT.parent / "d8/p9"
BOARD = ROOT / "src/n6_board.sv"
MAC = ROOT / "src/cmac_subsystem/cmac_subsystem_cmac_wrapper.sv"
FEC = BASE / "src/fec_observer.sv"


def verify():
    hashes = json.loads((ROOT / "overlay.json").read_bytes())
    for name, expected in hashes.items():
        if sha256((ROOT / name).read_bytes()).hexdigest() != expected:
            raise ValueError(f"Unexpected overlay bytes in {name}")
    if sha256(FEC.read_bytes()).hexdigest() != json.loads(
            (BASE / "manifest.json").read_bytes())["sha256"]["src/fec_observer.sv"]:
        raise ValueError("Unexpected fec_observer.sv")
    print("D8S3 source checks passed", flush=True)


def simulate(case, vivado, work):
    def run(name, *args):
        exe = vivado / "bin" / (name + (".bat" if os.name == "nt" else ""))
        result = subprocess.run([str(exe), *map(str, args)], cwd=work,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, errors="replace", timeout=600)
        output = result.stdout
        if result.returncode or re.search(r"^\s*(Fatal|ERROR|CRITICAL WARNING|FAIL)", output, re.M):
            raise RuntimeError(output[-2500:])
        return output

    def extract(source, module):
        data = source.read_bytes()
        offset = data.index(b"module " + module.encode())
        path = work / (module + ".sv")
        path.write_bytes(data[data.rindex(b"\x60timescale", 0, offset):])
        return path

    print("Simulating", case, flush=True)
    if case == "uart":
        files = [ROOT / "src/d8_management.sv", SIM / "trace_axi.sv", SIM / "uart_tb.sv"]
        top, marker = "tb", "D8S3_UART_PASS"
    else:
        capture = extract(MAC, "s3_capture")
        if case == "rx":
            files = [FEC, capture, extract(BOARD, "s3_ctrl"), SIM / "s3_tb.sv"]
            top, marker = "s3_tb", "D8S3_SIM_PASS"
        else:
            files = [BOARD, capture, SIM / "trace_axi.sv", SIM / "readback_tb.sv"]
            top, marker = "tb", "D8S3_READBACK_SIM_PASS"
    run("xvlog", "-sv", *files)
    run("xvlog", vivado / "data/verilog/src/glbl.v")
    run("xelab", "-L", "xpm", top, "glbl", "-s", "testbench")
    out = run("xsim", "testbench", "-runall")
    if marker not in out:
        raise RuntimeError(out[-1500:])
    if case == "rx" and sorted(map(int, re.findall(r"^CASE_OK (\d+) ", out, re.M))) != list(range(13)):
        raise ValueError("Incomplete RX cases")
    if case == "readback":
        result = trial((work / "trial.hex").read_text(), (work / "trial_confirm.hex").read_text())
        if result != "CH1_TO_ZERO":
            raise ValueError(result)
    print(marker, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vivado", type=Path, default=os.getenv("XILINX_VIVADO"))
    parser.add_argument("case", nargs="?", choices=["check", "all", "rx", "readback", "uart"], default="all")
    args = parser.parse_args()
    verify()
    if args.case != "check":
        home = args.vivado
        if not home and shutil.which("xvlog"):
            home = Path(shutil.which("xvlog")).parent.parent
        if not home:
            parser.error("Set --vivado to the Vivado installation directory")
        for test in (["rx", "readback", "uart"] if args.case == "all" else [args.case]):
            with tempfile.TemporaryDirectory(prefix="s3_") as folder:
                simulate(test, home.resolve(), Path(folder))
