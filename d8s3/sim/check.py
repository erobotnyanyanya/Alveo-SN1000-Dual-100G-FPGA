"""Decode the two simulated AXI snapshots."""
import re

def words(text, limit):
    lines = text.splitlines()
    need(0 < len(lines) <= limit, f"Expected 1..{limit} words")
    for i, s in enumerate(lines):
        need(re.fullmatch(r"[0-9A-Fa-f]{8}", s), f"Bad word on line {i+1}")
    return [int(x, 16) for x in lines]


MASK32 = 0xffffffff
FAILURES = {
    1: 'host lease or optical test active', 2: 'module readiness lost',
    3: 'TX reset observed', 4: 'lost lock during measurement or guard',
    5: 'bad capture state', 6: 'module timeout', 7: 'lock timeout',
    8: 'capture timeout', 9: 'RX reset not observed or held',
    10: 'already issued or conflicting reset', 11: 'invalid phase',
}


def need(ok, msg):
    if not ok:
        raise ValueError(msg)


def window(name, start, end):
    # The MAC records the live 32-bit counters. Subtract within each window
    # only. RX restart between windows can reset the entire counter bank.
    need(start[7] == 0x530009d8, f'{name} start flags {start[7]:08x}')
    need(end[7] & 0xfff1ffff == 0x530001d8, f'{name} end flags {end[7]:08x}')
    sticky = (end[7] >> 16) & 0xff
    delta = [(b-a) & MASK32 for a, b in zip(start[:7], end[:7])]
    corrected, unc, *symbols, cw = delta
    # 100G RS-FEC has about 19.53 million codewords/s. In 60 s the
    # denominator fits in 32 bits, unlike arbitrary symbol counts.
    need(1_160_000_000 <= cw <= 1_184_000_000 and corrected + unc <= cw,
         f'{name} implausible CW delta or reset')
    print(f'S3_{name} QSFP2 RX 60s map=0xd8 corrected={corrected}/{cw} '
          f'({100*corrected/cw:.5f}%) uncorrectable={unc} '
          f'CH1..4_symbol_delta_mod32={symbols} sticky=0x{sticky:02x}')
    expected = bool(any(symbols)) << 3 | bool(corrected) << 2 | bool(unc) << 1
    need(sticky == expected, f'{name} sticky/count disagreement or exact 32-bit wrap')
    if not sticky:
        return 'clean'
    if corrected and not unc and symbols[0] and not any(symbols[1:]):
        return 'ch1'
    return 'other'


def trial(raw, confirmed):
    a, b = words(raw, 48), words(confirmed, 48)
    for h in (a, b):
        need(len(h) == 48 and h[:2] == [0x4e364438, 0x12150130]
             and h[3:8] == [0, 0, 0, 0, 0xabcdfed0] and h[10] == 0x44385333
             and h[11] >> 24 == 0x53 and h[13:16] == [60000, 2000, 0xabcdfed0],
             'invalid D8S3 board layout')
    need(a[:8] == b[:8] and a[10:] == b[10:], 'terminal board reads disagree')
    status = a[11]
    phase, err = status & 15, (status >> 16) & 255
    print(f'S3_TRIAL status=0x{status:08x} phase={phase} error={err} '
          f'issued={status>>4&1} rx_seen={status>>5&1} tx_seen={status>>6&1} '
          f'samples={status>>12&15} relock_ms={a[12]}')
    need(phase == 10, FAILURES.get(err, 'trial incomplete'))
    # Four samples, ready and locked, no active resets, guard or TX event.
    need(status == 0x5300433a and a[12] < 15000, 'bad trial status or relock time')
    pre = window('PRE', a[16:24], a[24:32])
    post = window('POST', a[32:40], a[40:48])
    need(a[2] == 0x44385303, 'both PCIe links must be up and both leases idle')
    need(all(322000000 <= f <= 322550000 for h in (a, b) for f in h[8:10]),
         'bad MAC clock in trial header')
    if post != 'clean':
        return 'POST_ERRORS'
    if pre == 'ch1':
        return 'CH1_TO_ZERO'
    return 'BOTH_CLEAN' if pre == 'clean' else 'PRE_OTHER_ERRORS'
