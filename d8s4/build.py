"""Build SN1000 D8S4 offline through write_bitstream. No device access."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

import prepare
import validate

FLOW = prepare.ROOT / "flow"
STEPS = ("prepare", "project", "synth", "route", "check", "bit")


def vivado(tool, cwd, script, logfile, marker, *args):
    exe = shutil.which(tool)
    if not exe:
        raise SystemExit("Load the Vivado environment or supply --vivado")
    log = cwd / logfile
    if log.is_file():
        # A successful marker from a previous invocation cannot prove this run.
        from time import time_ns
        log.rename(log.with_name(f"{log.name}.{time_ns()}.previous"))
    command = [str(Path(exe).resolve()), "-mode", "batch", "-nojournal", "-notrace",
               "-log", logfile, "-source", str(script)]
    if args:
        command.extend(["-tclargs", *args])
    subprocess.run(command, cwd=cwd, check=True)
    if not log.is_file():
        raise SystemExit(f"Missing {log} (expected {marker})")
    lines = log.read_text(errors="replace").splitlines()
    if not any(line.startswith(marker) for line in lines) or any(
            line.startswith("ERROR:") for line in lines):
        raise SystemExit(f"Review {log} (expected {marker})")


def build(options):
    stage = options.output.resolve() / "p13"
    script, run = stage / "script", stage / "r4"
    if not str(stage).isascii() or any(c.isspace() for c in str(stage)):
        raise SystemExit("Use a short ASCII build path without spaces")
    digest = None
    for step in STEPS[STEPS.index(options.start):STEPS.index(options.until) + 1]:
        print("D8S4", step, flush=True)
        if step == "prepare":
            if stage.exists():
                raise SystemExit("p13 exists. Use --start or choose a fresh output directory.")
            prepare.prepare(options.upstream, stage)
            validate.verify_tree(stage)
            continue
        if step == "project":
            validate.verify_tree(stage)
            vivado(options.vivado, script, validate.D8 / "project.tcl",
                   "../project.log", "N6_PROJECT ")
            validate.sources(stage)
        elif step == "synth":
            validate.sources(stage)
            vivado(options.vivado, script, FLOW / "synth.tcl",
                   "../synth_final.log", "N6_SYNTH_PASS")
        elif step == "route":
            validate.sources(stage)
            if "N6_SYNTH_PASS" not in (stage / "synth_final.log").read_text(errors="replace"):
                raise SystemExit("Run synth first")
            vivado(options.vivado, run, FLOW / "link.tcl", "run.log", "D8S4_ROUTE_DONE")
        elif step in ("check", "bit"):
            # Starting directly at bit must still check reports and restore the routed DCP.
            if digest is None:
                digest = validate.review(run)
                vivado(options.vivado, run, validate.D8 / "qdma_timing.tcl",
                       "qcheck.log", "TIMING16_RECHECK_COMPLETE ")
            if step == "bit":
                stem = run / validate.IMAGE
                if any(stem.with_suffix(ext).exists() for ext in (".bit", ".ltx")):
                    raise SystemExit("Existing bit or probe file. Use a fresh build directory.")
                if validate.digest(run / "routed.dcp") != digest:
                    raise SystemExit("Routed checkpoint changed during review")
                vivado(options.vivado, run, FLOW / "bit.tcl", "bit.log",
                       "N6_LOCAL_BIT_DONE ", digest)
                if validate.review(run, export=True) != digest:
                    raise SystemExit("Routed checkpoint changed during export")
                print(stem.with_suffix(".bit"))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path, help="parent of a dedicated p13 directory")
    cli.add_argument("--start", choices=STEPS, default="prepare")
    cli.add_argument("--until", choices=STEPS, default="bit")
    cli.add_argument("--upstream", type=Path, help="pinned OpenNIC Shell checkout or prepared p9")
    cli.add_argument("--vivado", default="vivado.bat" if os.name == "nt" else "vivado")
    args = cli.parse_args()
    if STEPS.index(args.start) > STEPS.index(args.until):
        cli.error("--start must not follow --until")
    build(args)
