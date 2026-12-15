# Unique fixed words. Replay each guard in reverse after the monitor snapshot.
FIXED = {0:0x12150130, 0x5000:0x4E364438, 0x5004:1, 0x5008:1,
         0x5034:0x05EE0040, 8:1, 0x10:0x31}
GUARD = (*FIXED, 0x500C, 0x5030, 0x8000, 0x5018, 0x5014, 0x5010, 0x501C, 0x1000)
MONITOR = (*range(0x8004, 0x803C, 4), 0x8004)
READS = GUARD + MONITOR + GUARD[::-1]


def require(test, why):
    if not test:
        raise ValueError(why)


def uint(value, maximum=0xFFFFFFFF):
    return type(value) is int and 0 <= value <= maximum


def sample(obj):
    require(type(obj) is dict and uint(obj.get("atMs"),2**53-1), "bad sample timestamp")
    reads = obj.get("reads")
    require(type(reads) is list and len(reads)==len(READS), "wrong BAR2 read count")
    words = {}
    for offset, pair in zip(READS, reads):
        require(type(pair) is list and len(pair) == 2 and pair[0] == f"{offset:04X}"
                and uint(pair[1]), f"expected offset {offset:04X} and uint32")
        value = pair[1]
        require(offset not in words or words[offset]==value, f"torn read at {offset:04X}")
        if offset in FIXED:
            require(value == FIXED[offset], f"wrong BAR2 {offset:04X}={value:08X}")
        words[offset] = value
    port = words[0x500C]
    require(port in (0,1) and words[0x5030] == 1-port and words[0x8000] == (0x4E364300|port),
            "wrong port, monitor or PCIe block")
    require(words[0x8004]!=0 and words[0x8008] <= 0xFFFF and words[0x800C]<=255,
            "invalid monitor or missing snapshot")
    return words


