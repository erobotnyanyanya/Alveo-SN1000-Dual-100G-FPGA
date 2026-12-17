"""Reconstruct Packet Fabric SW9 and run offline Vivado steps through checkpoint review."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
S4 = ROOT.parent / 'd8s4'
sys.path.insert(0, str(S4))
import prepare as s4
import validate as checks

vivado = runpy.run_path(str(S4 / 'build.py'))['vivado']
findings = runpy.run_path(str(ROOT / 'review.py'))['findings']
STEPS = ('prepare', 'project', 'synth', 'route', 'audit', 'review')


def manifest():
    spec = json.loads((ROOT / 'overlay.json').read_bytes())
    delta = spec['changed']
    base = s4.manifest()['sha256']
    del base['src/d8_arm.sv']
    additions = {f'src/utility/d9_{name}.sv' for name in
                 ('arm', 'crossing', 'gate', 'mac_io', 'switch', 'watch')}
    if (len(delta) != 13 or delta.keys() - base.keys() != additions or
            set(delta) & s4.EXTERNAL or spec['userid'] != '0x44394631' or
            spec['switch_clock'] != 'cmac1'):
        raise ValueError('Unexpected SW9 overlay')
    spec['sha256'] = base | delta
    spec['changed'] = sorted(delta)
    return spec


def prepare(upstream, stage):
    spec = manifest()
    files = {}
    with tempfile.TemporaryDirectory() as tmp:
        p13 = Path(tmp) / 'p13'
        s4.prepare(upstream, p13)
        for name, expected in spec['sha256'].items():
            src = ROOT if name in spec['changed'] else p13
            data = (src / name).read_bytes()
            if hashlib.sha256(data).hexdigest() != expected:
                raise ValueError('Bad input or line endings: ' + name)
            files[name] = data
    stage.mkdir(parents=True, exist_ok=False)
    for name, data in files.items():
        path = stage / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    (stage / 'manifest.json').write_text(json.dumps(spec, indent=2), encoding='utf-8')
    (stage / 'board_files').mkdir()
    (stage / 'r4').mkdir()
    print(f'SW9: {len(files)} verified inputs in {stage}')


def verify(stage):
    spec = manifest()
    if json.loads((stage / 'manifest.json').read_bytes()) != spec:
        raise ValueError('Stale SW9 manifest')
    for name, digest in spec['sha256'].items():
        if hashlib.sha256((stage / name).read_bytes()).hexdigest() != digest:
            raise ValueError('Modified SW9 input: ' + name)
    # OpenNIC discovers modules by glob. Reject leftover files from another stage.
    for tree in ('src', 'constr', 'plugin'):
        for path in (stage / tree).rglob('*'):
            if path.is_file() and path.relative_to(stage).as_posix() not in spec['sha256']:
                raise ValueError('Unexpected source: ' + str(path))


def project_checks(stage):
    checks.phy.verify(stage, checks.D8 / 'phy/t1/pin_map.txt')
    checks.lab.check_project(stage)
    ip = stage / 'build/au45n/vivado_ip'
    checks.lab.check_hosts(ip)
    checks.lab.check_lab_ip(ip)
    xdc = (stage / 'build/au45n/run_params.xdc').read_text()
    if not re.search(r'CONFIG.USERID\s+"?0x44394631\b', xdc, re.I):
        raise ValueError('Bad SW9 USERID')


def build(options):
    stage = options.output.resolve() / 'sw9'
    script, run = stage / 'script', stage / 'r4'
    if not str(stage).isascii() or any(c.isspace() for c in str(stage)):
        raise SystemExit('Use a short ASCII build path without spaces')
    for step in STEPS[STEPS.index(options.start):STEPS.index(options.until) + 1]:
        print('SW9', step, flush=True)
        if step == 'prepare':
            if stage.exists():
                raise SystemExit('Choose a fresh directory or resume with --start')
            prepare(options.upstream, stage)
        verify(stage)
        if step == 'prepare':
            continue
        if step == 'project':
            vivado(options.vivado, script, checks.D8 / 'project.tcl',
                   '../project.log', 'N6_PROJECT ')
        project_checks(stage)
        if step == 'synth':
            vivado(options.vivado, script, S4 / 'flow/synth.tcl',
                   '../synth.log', 'N6_SYNTH_PASS')
        elif step == 'route':
            if 'N6_SYNTH_PASS' not in (stage / 'synth.log').read_text(errors='replace'):
                raise SystemExit('Run synth first')
            vivado(options.vivado, run, ROOT / 'link.tcl', 'run.log', 'D9_ROUTE_DONE')
        elif step == 'audit':
            if 'D9_ROUTE_DONE' not in (run / 'run.log').read_text(errors='replace'):
                raise SystemExit('Run route first')
            vivado(options.vivado, run, ROOT / 'audit_clock.tcl', 'audit.log',
                   'D9_AUDIT_DONE ', sys.executable)
        elif step == 'review':
            report = findings(stage, run)
            print(json.dumps(report, indent=2))
            if report['blocked_by']:
                raise SystemExit(2)


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('output', type=Path)
    cli.add_argument('--upstream', type=Path)
    cli.add_argument('--vivado', default='vivado.bat' if os.name == 'nt' else 'vivado')
    cli.add_argument('--start', choices=STEPS, default='prepare')
    cli.add_argument('--until', choices=STEPS, default='audit')
    args = cli.parse_args()
    if STEPS.index(args.start) > STEPS.index(args.until):
        cli.error('Start must precede or equal the final step')
    build(args)
