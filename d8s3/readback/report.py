"""Decode one capture offline. No Vivado, board, or capture from the author required."""
import argparse
from pathlib import Path
import re
from statistics import median
import sys

# Use exactly the same trial decoder as the AXI readback simulation.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "sim"))
from check import MASK32, need, trial, words


def link(log):
    durations = re.findall(r'^S3_MON_SECONDS (\d+)$', log, re.M)
    need(durations in (['60'], ['300']), 'bad monitor duration')
    duration = int(durations[0])
    boards = re.findall(r'^S3_BOARD ms=\d+ state=(\w+) mac0=(\d+) mac1=(\d+)$', log, re.M)
    need(len(boards) == duration//10 + 2, 'board samples missing')
    masks = [state for state, _, _ in boards]
    print(f'PCIe initial={masks[0]} both_up_idle={masks[1:].count("44385303")}/{len(masks)-1}')
    # Allow enumeration during the initial wait only. Every subsequent
    # observation must have two links, with no host lease or test armed.
    need(re.fullmatch('4438530[0-3]', masks[0]) and set(masks[1:]) == {'44385303'},
         'both PCIe links required during live verification')
    need(all(322000000 <= int(f) <= 322550000 for _, f0, f1 in boards[1:] for f in (f0, f1)),
         'bad MAC clock during live verification')
    rows = [[], []]
    for m in re.finditer(r'^S3_MON i=(\d+) p=([01]) ms=(\d+) words=([0-9a-f,]+)$', log, re.M):
        i, p, t = map(int, m.groups()[:3])
        w = words(m[4].replace(',', '\n'), 24)
        need(i == len(rows[p]) and len(w) == 24 and w[21] >> 24 == 0xf5, 'bad VIO layout')
        rows[p].append((t, w))
    clean = True
    for p, lane in enumerate(rows):
        pairs = list(zip(lane, lane[1:]))
        need(len(lane) == duration+1 and all(0 < t2-t1 < 3000 for (t1, _), (t2, _) in pairs),
             'missing or delayed VIO samples')
        seconds = (lane[-1][0] - lane[0][0])/1000
        def delta(j):
            return sum((b[j]-a[j]) & MASK32 for (_, a), (_, b) in pairs)
        locked = sum((w[0] & 0xf7ff) == (0xf081 if p else 0x3081)
                     and w[1] == MASK32 and w[2] & 0xffff == 0x1fff
                     and w[21] & 0xff01ffff == 0xf501d8d8 for _, w in lane)
        # Preserve the fail-closed check. Inform the operator when the issue
        # was already latched before the live interval rather than a new loss.
        history = [(w[21] >> 16) & 0xfe for _, w in lane]
        if any(history):
            print(f'S3_LATCHED QSFP{2-p} initial=0x{history[0]:02x} final=0x{history[-1]:02x} '
                  f'changed_in_window={int(len(set(history))>1)}')
        fec = [delta(12), delta(13)]
        symbols = [delta(i) for i in range(16, 20)]
        rates = [1000*((b[20]-a[20]) & MASK32)/(t2-t1) for (t1, a), (t2, b) in pairs]
        print(f'QSFP{2-p} {seconds:.3f}s lock={locked}/{duration+1} '
              f'last_flags=0x{lane[-1][1][0]:08x} last_lane={lane[-1][1][2]:04x}{lane[-1][1][1]:08x} '
              f'map=0x{lane[-1][1][21]&255:02x} cw_delta={delta(20)} cw_median_per_s={median(rates):.0f} '
              f'corrected={fec[0]} uncorrectable={fec[1]} symbol_delta={symbols} '
              f'good={delta(14)} fcs_errors={delta(15)}')
        clean &= (locked == duration+1 and not any(history) and duration-1 < seconds < duration+2
                  and all(15e6 < v < 25e6 for v in rates)
                  and not any(fec + symbols + [delta(15)]))
    return clean


def report(path):
    log = (path / 'observe.log').read_text(encoding='utf8')
    raw = (path / 'trial.hex').read_text()
    confirmed = (path / 'trial_confirm.hex').read_text()
    outcome = trial(raw, confirmed)
    print('S3_WINDOW_RESULT', outcome)
    if words(raw, 48)[12] >= 750:
        print('S3_LONG_RELOCK possible CMAC watchdog retry. Internal reset count unknown.')
    if outcome == 'BOTH_CLEAN':
        print('No baseline errors. The effect of restarting RX is unknown.')
    elif outcome == 'CH1_TO_ZERO':
        print('CH1 errors in PRE only. A single trial cannot establish causality.')

    modes = re.findall(r'^S3_CAPTURE seconds=(\d+)$', log, re.M)
    need(modes in (['0'], ['60'], ['300']), 'unknown capture mode')
    need(re.findall(r'^S3_TERMINAL .*$', log, re.M) ==
         ['S3_TERMINAL phase=10 stable=1 status=5300433a confirmed=5300433a'],
         'missing stable terminal state')
    need(log.splitlines()[-1] == 'S3_OBSERVATION_COMPLETE trial=1',
         'capture interrupted or failed')
    gpr = re.findall(r'^S3_GPR detail=([0-9a-f]{8}) pins=([0-9a-f]{8}) errors=([0-9a-f]{8})$', log, re.M)
    need(len(gpr) == 1, 'missing GPR2 status')
    detail, pins, errors = (int(x, 16) for x in gpr[0])
    print(f'GPR2 status=0x{detail:08x} pins=0x{pins:08x} errors={errors}')
    need(detail >> 21 == (0x52 << 3 | 3) and detail & 12 == 12 and
         not (pins & 0x0404) and not errors, 'check module initialization')
    if modes != ['0']:
        need(re.findall(r'^S3_MON_SECONDS (\d+)$', log, re.M) == modes, 'duration mismatch')
        need(link(log), 'live receive quality failed')
        print('S3_LIVE_CHECK_PASS')
    need(outcome in ('CH1_TO_ZERO', 'BOTH_CLEAN'), outcome)
    return outcome


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('capture', type=Path)
    args = cli.parse_args()
    try:
        report(args.capture)
    except (ValueError, OSError) as exc:
        sys.exit('S3_REVIEW_REQUIRED ' + str(exc))
