"""Offline host endpoint benchmark for SW9 and D8S4. No device access."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
RTL = (
    "utility/axi_stream_register_slice.sv", "utility/axi_stream_packet_buffer.sv",
    "utility/axi_stream_packet_fifo.sv", "utility/axi_stream_size_counter.sv",
    "utility/axi_lite_register.sv", "utility/level_trigger_cdc.sv", "utility/generic_reset.sv",
    "utility/crc32.v", "utility/d8_path_epoch.sv", "utility/d8_c2h.sv", "utility/d8_endpoint.sv",
    "packet_adapter/n6_rx_limit.sv", "packet_adapter/packet_adapter_register.v",
    "packet_adapter/packet_adapter_tx.sv", "packet_adapter/packet_adapter_rx.sv",
    "packet_adapter/packet_adapter.sv",
)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(base, bindir, output):
    stage = base.name
    if stage not in ("p13", "sw9"):
        raise ValueError("Use the staged p13 or sw9 directory")
    manifest = base / "manifest.json"
    expected = json.loads(manifest.read_bytes())["sha256"]
    src = base / "src"
    rtl = [src / rel for rel in RTL]
    wrapper = src / "utility/d8_qdma.sv"
    for path in [wrapper, *rtl]:
        if digest(path) != expected[path.relative_to(base).as_posix()]:
            raise ValueError(f"Unexpected source hash: {path}")
    ecc = base / "build/au45n/vivado_ip/qdma_subsystem_c2h_ecc/qdma_subsystem_c2h_ecc_sim_netlist.v"
    work = Path(tempfile.mkdtemp(prefix=stage + "_", dir=output))
    print(work, flush=True)
    if not ecc.is_file():
        checkpoint = ecc.parent / "qdma_subsystem_c2h_ecc.dcp"
        if not checkpoint.is_file():
            raise FileNotFoundError("Run the synth step to produce the ECC model or checkpoint")
        ecc = work / ecc.name
        subprocess.run([bindir / "vivado.bat", "-mode", "batch", "-nojournal",
                        "-source", HERE.parents[1] / "d8s4/sim/model.tcl", "-tclargs",
                        checkpoint, ecc], cwd=work, check=True, timeout=300)
    # Replace only the QDMA hard IP wrapper. Keep its exact port declarations.
    qdma = work / "qdma_model.sv"
    raw = wrapper.read_text(encoding="ascii")
    qdma.write_text(raw[:raw.index("\n);") + 3] + "\n" +
                    (HERE / "qdma_body.svh").read_text(encoding="ascii"), encoding="ascii")
    tb = HERE / "perf_tb.sv"
    inputs = {str(p): digest(p) for p in [manifest, wrapper, *rtl, ecc, qdma, tb]}
    (work / "inputs.json").write_text(json.dumps(inputs, indent=2), encoding="utf8")

    def launch(tool, *args):
        log = work / (tool + ".out")
        with log.open("wb") as out:
            rc = subprocess.run([bindir / (tool + ".bat"), *args], cwd=work, timeout=180,
                                stdout=out, stderr=subprocess.STDOUT).returncode
        text = log.read_text(encoding="utf8", errors="replace")
        if rc or re.search(r"^\s*(Fatal|ERROR|CRITICAL WARNING|FAIL)", text, re.M):
            raise RuntimeError(f"{log}\n{text[-2200:]}")
        return text

    launch("xvlog", "-sv", *rtl, ecc, qdma, tb)
    launch("xelab", "--O0", "-L", "xpm", "-L", "unisims_ver", "perf_tb", "glbl", "-s", "perf")
    result = launch("xsim", "perf", "-runall")
    lines = [s for s in result.splitlines() if s.startswith("PERF_")]
    print("\n".join(lines), flush=True)
    if not lines or lines[-1] != "PERF_PASS" or any(digest(Path(p)) != v for p, v in inputs.items()):
        raise RuntimeError("Missing PASS or changed inputs")
    (work / "results.txt").write_text("\n".join(lines) + "\n", encoding="utf8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", type=Path, help="Staged p13 or sw9 directory after IP generation")
    parser.add_argument("--bin", type=Path, required=True, help="Vivado bin directory on Windows")
    parser.add_argument("--out", type=Path, required=True, help="Parent of a new temporary simulation directory")
    options = parser.parse_args()
    options.out.mkdir(parents=True, exist_ok=True)
    run(options.stage.resolve(strict=True), options.bin.resolve(strict=True), options.out.resolve())
