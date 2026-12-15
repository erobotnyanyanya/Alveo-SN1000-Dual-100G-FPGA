"""Run XSim in an isolated directory. Argument is the pinned taxi checkout."""
from pathlib import Path
import subprocess, sys, tempfile

root = Path(__file__).resolve().parents[1]
taxi = Path(sys.argv[1]).resolve() / 'src'
deps = [taxi / p for p in (
    'axis/rtl/taxi_axis_if.sv', 'sync/rtl/taxi_sync_reset.sv',
    'sync/rtl/taxi_sync_signal.sv', 'axis/rtl/taxi_axis_async_fifo.sv',
    'axis/rtl/taxi_axis_pad.sv')]
sources = [f for folder in ('optics/rtl', 'optics/tb', 'c3', 'd8/p9/src/utility')
           for f in sorted((root / folder).glob('d8_*.sv' if folder.endswith('utility') else '*.sv'))]
ext = '.bat' if sys.platform == 'win32' else ''
with tempfile.TemporaryDirectory() as work:
    def run(tool, *args):
        result = subprocess.run([tool + ext, *args], cwd=work, check=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return result.stdout

    try:
        run('xvlog', '-sv', *deps, *sources)
        for top, marker in [('tb_forward', b'ALL_TESTS_PASSED'),
                            ('tb_optical_test', b'OPTICAL_TEST_SIM_PASSED')]:
            run('xelab', top, '-s', top)
            output = run('xsim', top, '-runall')
            if marker not in output or b'Fatal:' in output or b'ERROR:' in output:
                sys.stdout.buffer.write(output)
                raise SystemExit(1)
            print(marker.decode())
    except subprocess.CalledProcessError as exc:
        sys.stdout.buffer.write(exc.stdout)
        raise
