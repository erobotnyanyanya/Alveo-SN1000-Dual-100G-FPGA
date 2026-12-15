"""Audit the archived D8 standalone optical counters. Standard library only."""
from pathlib import Path


def require(ok, why):
    if not ok:
        raise ValueError(why)


samples = {}
for line in Path(__file__).with_name("counters.txt").read_text().splitlines():
    tag, *fields = line.split()
    row = dict(item.split("=", 1) for item in fields)
    key = (tag, int(row["i"]), int(row.get("port", -1)))
    require(key not in samples, f"Duplicate {key}")
    samples[key] = row

require(len(samples) == 3627, "Unexpected number of records")
for i in range(725):
    health = samples["HEALTH", i, -1]
    for port in (0, 1):
        fec = samples["FEC5", i, port]
        rate = samples["RATE", i, port]
        prev = samples["RATE", i-1, port]
        require(all(int(rate[k]) >= int(prev[k]) for k in ("ms", "cycles", "sent", "good")),
                f"Counter regression at {i}, {port}")
        require(fec["sym"] == "0,0,0,0" and all(int(fec[k]) == 0 for k in ("corrected", "unc", "fcs"))
                and int(rate["bad"]) == int(rate["faults"]) == 0, f"Errors at {i}, {port}")

for port in (0, 1):
    tx = samples["RATE", 724, port]
    rx = samples["RATE", 724, 1-port]
    require(int(tx["sent"]) == int(rx["good"]) == 5_500_000_000, "Frame count mismatch")
    seconds = int(tx["cycles"]) / 322_265_625
    gbps = int(tx["sent"]) * 8216 * 8 / seconds / 1e9
    print(f"QSFP{2-port} -> QSFP{1+port}: {tx['sent']} frames, {seconds:.3f} s, {gbps:.6f} Gb/s")
print("PASS 725 samples per direction")
