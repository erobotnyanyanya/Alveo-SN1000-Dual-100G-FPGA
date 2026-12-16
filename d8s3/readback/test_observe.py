"""Run the D8S3 Tcl reader against mock AXI/VIO targets without Vivado."""
import contextlib
import io
from pathlib import Path
import sys
import tempfile
import tkinter
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import report


def lines(data):
    return '\n'.join(f'{v:08x}' for v in data)


SCRIPT = (HERE/'observe.tcl').read_text()
MOCK = r"""
rename puts native_puts
proc puts {args} {
    if {[llength $args] == 2} {native_puts {*}$args}
}
set reads 0
set now 0
set code 0x44385333
set rail 0.850
proc current_hw_device {} {return xcu26_mock}
rename clock real_clock
proc clock {args} {return $::now}
rename after real_after
proc after {ms} {incr ::now $ms}
proc create_hw_axi_txn {name a args} {
    if {[lrange $args 2 4] ne "-type read -len"} {error "Only reads allowed"}
    set n [lindex $args end]
    set base [scan [lindex $args 1] %x]
    if {$a eq "board"} {
        if {$base || $n ni {10 48}} {error "board address"}
        set words [lrange $::board 0 [expr {$n-1}]]
        if {$n==48} {
            incr ::reads
            if {$::reads<=$::polls} {lset words 11 53000302}
            if {$::reads>$::polls+1} {
                lset words 8 13356000
                if {$::unstable} {lset words 26 00000000}
            }
        }
    } elseif {!$base && $n in {10 14}} {
        set words [lrange $::header 0 [expr {$n-1}]]
    } else {error "Unexpected address"}
    if {$::rev} {set words [lreverse $words]}
    return [join $words _]
}
proc get_property {key a} {
    switch $key {
        REGISTER.USERCODE {return $::code}
        STATUS.RRESP {return OKAY}
        DATA {return $a}
        REGISTER.IR.BIT5_DONE - REGISTER.BOOT_STATUS {return 1}
        REGISTER.CONFIG_STATUS {return 0x109079fc}
        VCCINT {return $::rail}
        VCCBRAM {return 0.844}
        VCCAUX {return 1.790}
        TEMPERATURE {return 50.2}
        INSTANCE_NAME {return [format {shell/port_debug[%s]/status_vio} $a]}
        PROBE_PORT_BITS {return 0}
        PROBE_PORT_BIT_COUNT {return [lindex {80 256 192} [lindex $a 1]]}
        INPUT_VALUE {
            lassign $a p n
            if {$n==0} {return [expr {$p ? "1fffffffffff0000f081" : "1fffffffffff00003081"}]}
            if {$n==1} {return 0}
            set cw [expr {(0xf0000000+19531250*($::now/1000))&0xffffffff}]
            return [format f501d8d8%08x%032x $cw 0]
        }
        default {error "unknown property $key"}
    }
}
proc get_hw_probes {args} {
    if {[string match {*vio_output*} [lindex $args end]]} {return {}}
    return [list [list [lindex $args 2] [lindex [lindex $args end] end]]]
}

proc get_hw_sysmons {args} {return mon}
proc get_hw_vios {args} {return {0 1 x y z}}
proc get_hw_axis {args} {return {board gpr}}
proc set_property {name value target} {
    if {$name ni {PROBES.FILE FULL_PROBES.FILE}} {error "unexpected set_property"}
}
foreach p {refresh_hw_device refresh_hw_sysmon refresh_hw_vio run_hw_axi delete_hw_axi_txn} {
    proc $p {args} {}
}
"""


def board():
    # Three counters wrap in the PRE window. After the local reset, a
    # nonzero initial counter is fine if there are no further increments.
    pre = [0xff000000, 0, 0xfe000000, 0, 0, 0, 0xfa000000, 0x530009d8]
    post = [12, 0, 5, 0, 0, 0, 101, 0x530009d8]
    end = pre.copy()
    for i, amount in ((0, 125000000), (2, 150000000), (6, 1171875000)):
        end[i] = (pre[i]+amount) & 0xffffffff
    end[7] = 0x530c01d8
    return [0x4e364438, 0x12150130, 0x44385303, 0, 0, 0, 0, 0xabcdfed0,
            322265600, 322265600, 0x44385333, 0x5300433a, 25, 60000, 2000,
            0xabcdfed0, *pre, *end, *post, *post[:6], 1171875101, 0x530001d8]


def fake(rev=0, polls=7, unstable=0):
    t = tkinter.Tcl()
    t.eval(SCRIPT)
    t.eval(MOCK)
    header = [0x47505232, 0, 0, 0, 0, 0x5260000c, 0, 0xabcdfed0,
              0x9c9c9999, 0, 0, 0, 0, 0]
    for k, v in dict(polls=polls, rev=rev, unstable=unstable,
                     board=lines(board()), header=lines(header)).items():
        t.setvar(k, v)
    return t


def capture(t, folder, seconds=0):
    path = Path(folder) / 'sample'
    ltx = Path(folder) / 'mock.ltx'
    ltx.touch()
    t.call('::d8s3::readback', ltx.as_posix(), path.as_posix(), seconds)
    return path


class Observation(unittest.TestCase):
    def setUp(self):
        self.trace = io.StringIO()
        redirect = contextlib.redirect_stdout(self.trace)
        redirect.__enter__()
        self.addCleanup(redirect.__exit__, None, None, None)

    def test_read_only(self):
        self.assertFalse(any(x in SCRIPT for x in ('-type write', 'program_hw', 'commit_hw',
                                                   'boot_hw', 'reset_hw')))
        self.assertIn('-type read', SCRIPT)
        t = fake()
        for cmd in ('get_words_s3 board 0 49', 'get_words_s3 gpr 0x100ffc 2',
                    'get_words_s3 gpr 0x104000 1', 'get_words_s3 gpr 0x100000 65',
                    'set code 0x44385332; guard_s3 dev START',
                    'set rail 0.72; guard_s3 dev WATCH'):
            with self.subTest(cmd=cmd), self.assertRaises(tkinter.TclError):
                t.eval(cmd.replace('get_words_s3', '::d8s3::get_words_s3').replace('guard_s3', '::d8s3::guard_s3'))

    def test_replay(self):
        for reverse, duration in ((0, 60), (1, 300)):
            with self.subTest(reverse=reverse), tempfile.TemporaryDirectory() as folder:
                t = fake(reverse)
                path = capture(t, folder, duration)
                self.assertEqual(int(t.getvar('reads')), 9)
                log = (path/'observe.log').read_text()
                self.assertEqual(report.report(path), 'CH1_TO_ZERO')
                self.assertIn('S3_LIVE_CHECK_PASS', self.trace.getvalue())
                self.assertIn('corrected=125000000/1171875000', self.trace.getvalue())
                self.assertIn('CH1..4_symbol_delta_mod32=[150000000, 0, 0, 0]', self.trace.getvalue())
                self.assertIn(f'cw_delta={19531250 * duration}', self.trace.getvalue())
                self.assertFalse(report.link(log.replace('00003081', '00003084', 1)))
                self.assertFalse(report.link(log.replace('f501d8d8', 'f501e4e4', 1)))
                self.assertFalse(report.link(log.replace('f501d8d8', 'f541d8d8')))
                self.assertIn('initial=0x40 final=0x40 changed_in_window=0', self.trace.getvalue())
                self.assertFalse(report.link(log.replace('f501d8d8', 'f541d8d8', 1)))
                self.assertIn('changed_in_window=1', self.trace.getvalue())
                with self.assertRaises(ValueError):
                    report.link(log.replace('44385303', '44385301'))
                with self.assertRaises(ValueError):
                    report.link(log.replace(' p=1 ', ' p=9 ', 1))
                (path/'trial_confirm.hex').write_text(lines(board()[:-1]))
                with self.assertRaises(ValueError):
                    report.report(path)

    def test_slow_module_init(self):
        with tempfile.TemporaryDirectory() as folder:
            t = fake(polls=136)
            path = capture(t, folder)
            self.assertEqual(report.report(path), 'CH1_TO_ZERO')
            self.assertNotIn('S3_MON ', (path/'observe.log').read_text())
            with self.assertRaises(tkinter.TclError):
                capture(t, folder)

    def test_bad_capture(self):
        with tempfile.TemporaryDirectory() as folder:
            t = fake()
            path = capture(t, folder)
            log = path / 'observe.log'
            original = log.read_text()
            log.write_text(original.split('S3_OBSERVATION_COMPLETE')[0])
            with self.assertRaisesRegex(ValueError, 'interrupted'):
                report.report(path)
            log.write_text(original)
            h = board()
            h[40] += 1
            h[42] += 1
            h[47] |= 0xc0000
            for name in ('trial.hex', 'trial_confirm.hex'):
                (path / name).write_text(lines(h))
            with self.assertRaisesRegex(ValueError, 'POST_ERRORS'):
                report.report(path)

    def test_terminal(self):
        for polls, unstable in ((150, 0), (0, 1)):
            with self.subTest(polls=polls), tempfile.TemporaryDirectory() as folder:
                t = fake(polls=polls, unstable=unstable)
                with self.assertRaises(tkinter.TclError):
                    capture(t, folder)
                self.assertIn('stable=0', (Path(folder)/'sample/observe.log').read_text())
                if polls:
                    self.assertEqual(int(t.getvar('now')), 280200)

    def test_clean(self):
        with tempfile.TemporaryDirectory() as folder:
            t = fake()
            h = board()
            h[12] = 750
            h[16:32] = h[32:48]
            t.setvar('board', lines(h))
            path = capture(t, folder)
            self.assertEqual(report.report(path), 'BOTH_CLEAN')
            self.assertIn('S3_LONG_RELOCK', self.trace.getvalue())
            log = path/'observe.log'
            log.write_text(log.read_text().replace('9c9c9999', '9c9c9c9c'))
            with self.assertRaisesRegex(ValueError, 'module initialization'):
                report.report(path)

    def test_counters(self):
        def outcome(h):
            return report.trial(lines(h), lines(h))
        h = board()
        h[12] = 750
        self.assertEqual(outcome(h), 'CH1_TO_ZERO')
        h[16:32] = h[32:48]
        self.assertEqual(outcome(h), 'BOTH_CLEAN')
        h[40] += 1
        h[42] += 1
        h[47] |= 0xc0000
        self.assertEqual(outcome(h), 'POST_ERRORS')
        h = board()
        h[26], h[27] = h[18], h[26]
        self.assertEqual(outcome(h), 'PRE_OTHER_ERRORS')
        for index, mask in ((2, 1), (10, 1), (11, 1), (11, 0x20), (11, 0x40), (11, 0x80),
                            (11, 0x1000), (13, 1), (14, 1), (23, 0x800), (31, 0x100000),
                            (39, 1), (40, 1), (46, 1 << 31), (47, 0x80000), (47, 0x40000),
                            (47, 0x20000), (47, 0x800000), (47, 0x400000), (47, 0x200000)):
            h = board()
            h[index] ^= mask
            with self.subTest(index=index, mask=mask), self.assertRaises(ValueError):
                outcome(h)


if __name__ == '__main__':
    if not unittest.main(exit=False).result.wasSuccessful():
        sys.exit(1)
    print('S3_OBSERVE_TEST_PASS')
