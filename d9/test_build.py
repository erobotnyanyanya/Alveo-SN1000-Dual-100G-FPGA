"""Check the public manifest and build boundaries without Vivado or network access."""
import runpy
from pathlib import Path
import tempfile
import unittest

flow = runpy.run_path(str(Path(__file__).with_name('build.py')))


class OverlayTests(unittest.TestCase):
    def test_overlay(self):
        spec = flow['manifest']()
        hashes = spec['sha256']
        self.assertEqual(len(hashes), 105)
        self.assertNotIn('src/d8_arm.sv', hashes)
        self.assertIn('src/utility/d9_arm.sv', hashes)
        self.assertTrue(flow['s4'].EXTERNAL <= hashes.keys())
        for name in spec['changed']:
            data = (flow['ROOT'] / name).read_bytes()
            self.assertEqual(flow['hashlib'].sha256(data).hexdigest(), hashes[name])

    def test_modified_or_extra_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            src = stage / 'src'
            src.mkdir()
            top = src / 'top.sv'
            top.write_bytes(b'test')
            spec = {'sha256': {'src/top.sv': flow['hashlib'].sha256(b'test').hexdigest()}}
            (stage / 'manifest.json').write_text(flow['json'].dumps(spec))
            verify = flow['verify']
            from unittest.mock import patch
            with patch.dict(verify.__globals__, manifest=lambda: spec):
                verify(stage)
                extra = src / 'stale.sv'
                extra.touch()
                with self.assertRaisesRegex(ValueError, 'Unexpected source'):
                    verify(stage)
                extra.unlink()
                top.write_bytes(b'changed')
                with self.assertRaisesRegex(ValueError, 'Modified SW9'):
                    verify(stage)

    def test_missing_audit_blocks(self):
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp) / 'sw9'
            result = flow['findings'](stage, stage / 'r4')
            self.assertIn('post-route audit not available', result['blocked_by'])


if __name__ == '__main__':
    unittest.main()
