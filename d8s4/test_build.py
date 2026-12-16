"""Exercise the Python driver with a fake Vivado process and synthetic files."""
from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import patch

import build
import validate


class DriverTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.run_dir = self.root / "p13/r4"
        self.run_dir.mkdir(parents=True)
        (self.root / "p13/script").mkdir()
        self.route = self.run_dir / "routed.dcp"
        self.route.write_bytes(b"synthetic checkpoint")
        self.sha = validate.digest(self.route)
        self.calls = []
        self.opts = SimpleNamespace(output=self.root, start="project", until="bit", vivado="stub")
        for target, kwargs in [
            ("build.shutil.which", dict(return_value="stub")),
            ("build.subprocess.run", dict(side_effect=self.stub)),
            ("validate.verify_tree", {}),
            ("validate.sources", {}),
            ("validate.review", dict(return_value=self.sha)),
        ]:
            context = patch(target, **kwargs)
            context.start()
            self.addCleanup(context.stop)

    def stub(self, cmd, cwd, check):
        script = Path(cmd[cmd.index("-source") + 1])
        self.assertTrue(check and script.is_file())
        self.calls.append(script.name)
        markers = {
            "project.tcl": "N6_PROJECT parameters",
            "synth.tcl": "N6_SYNTH_PASS",
            "link.tcl": "D8S4_ROUTE_DONE",
            "qdma_timing.tcl": "TIMING16_RECHECK_COMPLETE 371",
            "bit.tcl": "N6_LOCAL_BIT_DONE 0x44385334",
        }
        if script.name == "bit.tcl":
            self.assertEqual(cmd[-2:], ["-tclargs", self.sha])
        (cwd / cmd[cmd.index("-log") + 1]).write_text(markers[script.name])

    def test_through_bit(self):
        build.build(self.opts)
        self.assertEqual(self.calls, ["project.tcl", "synth.tcl", "link.tcl",
                                      "qdma_timing.tcl", "bit.tcl"])
        validate.review.assert_called_with(self.run_dir, export=True)

    def test_failed_review_stops_resume(self):
        self.opts.start = "bit"
        validate.review.side_effect = ValueError("negative slack")
        with self.assertRaisesRegex(ValueError, "negative slack"):
            build.build(self.opts)
        self.assertEqual(self.calls, [])

    def test_replaced_checkpoint(self):
        self.opts.start = "bit"
        self.route.write_bytes(b"changed")
        with self.assertRaisesRegex(SystemExit, "checkpoint changed"):
            build.build(self.opts)
        self.assertEqual(self.calls, ["qdma_timing.tcl"])

    def test_incomplete_run(self):
        self.opts.start = "bit"
        build.subprocess.run.side_effect = lambda *a, **k: None
        (self.run_dir / "qcheck.log").write_text("TIMING16_RECHECK_COMPLETE 371")
        with self.assertRaisesRegex(SystemExit, "TIMING16"):
            build.build(self.opts)


if __name__ == "__main__":
    unittest.main()
