"""Assemble a separate D8S3 source tree. No Vivado or board access."""
import argparse
import json
from urllib.request import urlopen
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BASE = ROOT.parent / "d8/p9"
UPSTREAM = "https://raw.githubusercontent.com/Xilinx/open-nic-shell/940907fc99fc8d73dbea0028b3a23095a660a42a/"
EXTERNAL = {
    "src/system_config/cms_subsystem.sv",
    "src/qdma_subsystem/vivado_ip/qdma_subsystem_c2h_ecc.tcl",
}


def manifest():
    spec = json.loads((BASE / "manifest.json").read_bytes())
    hashes = spec["sha256"]
    delta = json.loads((ROOT / "overlay.json").read_bytes())
    if len(delta) != 6 or not delta.keys() <= hashes.keys() - EXTERNAL:
        raise ValueError("Unexpected D8S3 file list")
    hashes.update(delta)
    spec.update(variant="d8s3_rx0", userid="0x44385333", changed=sorted(delta))
    return spec


def prepare(upstream, output):
    spec = manifest()
    hashes = spec["sha256"]
    delta = spec["changed"]
    files = {}
    for name, expected in hashes.items():
        if name in EXTERNAL and upstream is None:
            with urlopen(UPSTREAM + name, timeout=60) as reply:
                data = reply.read()
        else:
            source = upstream if name in EXTERNAL else ROOT if name in delta else BASE
            data = (source / name).read_bytes()
        if sha256(data).hexdigest() != expected:
            raise ValueError(f"Check revision and line endings of {name}")
        files[name] = data
    output.mkdir(parents=True, exist_ok=False)
    for name, data in files.items():
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    (output / "manifest.json").write_text(json.dumps(spec, indent=2), encoding="utf-8")
    (output / "board_files").mkdir()
    (output / "r4").mkdir()
    print(f"D8S3: {len(files)} verified source files in {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new directory")
    parser.add_argument("--upstream", required=True, type=Path,
                        help="OpenNIC Shell checkout or prepared D8 p9 directory")
    args = parser.parse_args()
    prepare(args.upstream, args.output)
