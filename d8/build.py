"""Rebuild the D8 P9/R4 lab candidate without hardware access."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent
FLOW = ROOT / "dual_x8"
UPSTREAM = "https://raw.githubusercontent.com/Xilinx/open-nic-shell/940907fc99fc8d73dbea0028b3a23095a660a42a/"
EXTERNAL = {"src/system_config/cms_subsystem.sv",
            "src/qdma_subsystem/vivado_ip/qdma_subsystem_c2h_ecc.tcl"}
STEPS = ["prepare", "project", "synth", "route", "bit"]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path, help="short, dedicated build directory")
    cli.add_argument("--until", choices=STEPS, default="bit")
    cli.add_argument("--start", choices=STEPS, default="prepare")
    cli.add_argument("--upstream", type=Path, help="local OpenNIC Shell checkout")
    cli.add_argument("--vivado", default="vivado.bat" if os.name == "nt" else "vivado")
    args = cli.parse_args()
    if STEPS.index(args.start) > STEPS.index(args.until):
        cli.error("--start must precede or equal --until")
    stage = args.output.resolve() / "p9"
    if any(c.isspace() for c in str(stage)) or not str(stage).isascii():
        cli.error("use a short ASCII output path without spaces")
    script, run = stage / "script", stage / "r4"
    manifest = ROOT / "p9/manifest.json"
    hashes = json.loads(manifest.read_bytes())["sha256"]
    env = os.environ.copy()
    env["PATH"] = str(Path(sys.executable).parent) + os.pathsep + env["PATH"]

    def check(path, data):
        if sha256(data).hexdigest() != hashes[path]:
            raise SystemExit(f"Unexpected source bytes: {path}. Check revision and line endings.")

    def python(name, *params):
        subprocess.run([sys.executable, "-B", FLOW / name, *params], env=env, check=True)

    def vivado(cwd, name, log, marker, *params):
        exe = shutil.which(args.vivado)
        if not exe:
            raise SystemExit("Vivado missing. Set --vivado or load the Vivado environment.")
        subprocess.run([exe, "-mode", "batch", "-nojournal", "-notrace", "-log", log,
                        "-source", FLOW / (name + ".tcl"), *params], cwd=cwd, check=True, env=env)
        if marker not in (cwd / log).read_text(errors="replace"):
            raise SystemExit(f"Missing {marker} in {cwd / log}")

    for step in STEPS[STEPS.index(args.start):STEPS.index(args.until)+1]:
        print("D8", step, flush=True)
        if step == "prepare":
            if stage.exists():
                cli.error("p9 already exists. Choose another output or resume with --start.")
            files = {}
            for path in hashes:
                if path in EXTERNAL and not args.upstream:
                    with urlopen(UPSTREAM + path, timeout=60) as response:
                        data = response.read()
                else:
                    folder = args.upstream if path in EXTERNAL else ROOT / "p9"
                    data = (folder / path).read_bytes()
                check(path, data)
                files[path] = data
            stage.mkdir(parents=True)
            for path, data in files.items():
                target = stage / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
            shutil.copyfile(manifest, stage / "manifest.json")
            (stage / "board_files").mkdir()
            run.mkdir()
            python("opt/ltx_check.py", "--stage", stage, "--rtl-only")
            print(f"Verified {len(files)} inputs")
            continue
        if (stage / "manifest.json").read_bytes() != manifest.read_bytes():
            raise SystemExit("Build manifest differs from checkout")
        for path in hashes:
            check(path, (stage / path).read_bytes())
        if step == "project":
            vivado(script, "project", "../project.log", "N6_PROJECT ")
        if step in ("project", "synth"):
            python("phy/verify.py", stage, "--pinmap", FLOW / "phy/t1/pin_map.txt")
            python("opt/ltx_check.py", "--stage", stage, "--sources-only")
        if step == "synth":
            vivado(script, "synth", "../synth_final.log", "N6_SYNTH_PASS")
        if step == "route":
            vivado(run, "link", "run.log", "D8_POST_ROUTE_PASS")
            python("check.py", run)
            vivado(run, "qdma_timing", "qcheck.log", "TIMING16_RECHECK_COMPLETE")
        if step == "bit":
            vivado(run, "bit", "bit.log", "N6_LOCAL_BIT_DONE", "-tclargs", "run.log")
            python("check.py", run, "--bit")
            print(run / "n6_4e364438_lab.bit")


if __name__ == "__main__":
    main()
