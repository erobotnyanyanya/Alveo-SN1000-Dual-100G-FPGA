"""Assemble a separate D8S3 source tree. No Vivado or board access."""
import argparse
import json
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BASE = ROOT.parent / "d8/p9"
EXTERNAL = {
    "src/system_config/cms_subsystem.sv",
    "src/qdma_subsystem/vivado_ip/qdma_subsystem_c2h_ecc.tcl",
}


def prepare(upstream, output):
    hashes = json.loads((BASE / "manifest.json").read_bytes())["sha256"]
    delta = json.loads((ROOT / "overlay.json").read_bytes())
    if len(delta) != 6 or not delta.keys() <= hashes.keys() - EXTERNAL:
        raise ValueError("Unexpected D8S3 file list")
    files = {}
    for name, expected in hashes.items():
        if name in delta:
            source, expected = ROOT, delta[name]
        else:
            source = upstream if name in EXTERNAL else BASE
        data = (source / name).read_bytes()
        if sha256(data).hexdigest() != expected:
            raise ValueError(f"Check revision and line endings of {name}")
        files[name] = data
    output.mkdir(parents=True, exist_ok=False)
    for name, data in files.items():
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    print(f"D8S3: {len(files)} verified source files in {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new directory")
    parser.add_argument("--upstream", required=True, type=Path,
                        help="OpenNIC Shell checkout or prepared D8 p9 directory")
    args = parser.parse_args()
    prepare(args.upstream, args.output)
