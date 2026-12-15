import snapshot as d8
import re
from pathlib import Path

def verify(offsets):
    raw = Path("d8.log").read_text(errors="replace")
    groups = {}
    for line in raw.splitlines():
        if not line.startswith("D8_ABI "):
            continue
        tag, pid, boot, sample, pos, addr, value = line.split()
        key = (int(pid), int(boot), int(sample))
        words = groups.setdefault(key, [])
        d8.require(len(words)==int(pos) and int(addr,16)==offsets[int(pos)], "out-of-order read")
        words.append([f"{int(addr,16):04X}",int(value,16)])
    starts = [(0,0),(1,0),(0,1)]
    d8.require(set(groups)=={(p,b,i) for p,b in starts for i in range(3)} and
               re.search("^D8_PATH_PASS ",raw,re.M), "missing boot or test completion")
    for p,b in starts:
        prev = 0
        for i in range(3):
            values = groups[p,b,i]

            try:
                r = d8.sample(dict(reads=values,atMs=i))
            except ValueError as e:
                if i!=2 or str(e)!="torn read at 8004":
                    raise
                continue
            d8.require(i!=2, "torn snapshot accepted")
            d8.require(r[0x500C]==p and r[0x5014]==0x82 and r[0x8004]>prev and
                       not any(r[k] for k in (0x1000,0x5010,0x5018,0x501c)), "wrong port or non-idle")
            prev = r[0x8004]
        print(f"D8_ABI_OK port={p} boot={b} stable=2 torn_rejected=1")
    print("D8_ABI_PASS 405 simulated BAR2 reads")
