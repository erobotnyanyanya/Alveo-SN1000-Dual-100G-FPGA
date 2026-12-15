"""Shared VIO/LTX schema checks used by D8."""
import re
WIDTHS = {
    "control": {"probe_in0": 32, "probe_out0": 10},
    "test": {"probe_in0": 32, "probe_in1": 147, "probe_out0": 3},
    "status": {"probe_in0": 80, "probe_in1": 256, "probe_in2": 192},
}


def need(ok, msg):
    if not ok:
        raise ValueError(msg)


def expect(s, *terms):
    for term in terms:
        need(term in s, f"unverified RTL mapping {term}")


def bit_map(core, kind):
    """Expand each physical VIO port to indexed bit labels in LSB-first order."""
    label = core["name"]
    fields = {k:[None]*v for k,v in WIDTHS[kind].items()}
    seen = set()
    for pin in core["pins"]:
        port = pin["name"]
        need(port in fields and pin["direction"]==("IN" if port.startswith("probe_in") else "OUT")
             and pin["portIndex"]==int(port[-1]), f"{label}: unknown port {port}")
        need(pin["id"] not in seen, f"{label}: duplicate probe id")
        seen.add(pin["id"])
        lo,hi = pin["leftIndex"],pin["rightIndex"]
        need(0<=lo<=hi<len(fields[port]) and len(pin["nets"])==1,f"{label}: invalid {port} span")
        net = pin["nets"][0]
        if net["isBus"]:
            names = [s["name"] for s in reversed(net["subnets"])]
        else:
            names = [net["name"]]
        need(len(names)==hi-lo+1 and all(names),f"{label}: invalid {port} subnet count")
        for offset,name in enumerate(names,lo):
            need(fields[port][offset] is None, f"{label}: overlapping {port} bit {offset}")
            fields[port][offset] = name
    for port,bits in fields.items():
        # The legacy 10-bit control output is unused by C4. Vivado may omit it.
        if kind=="control" and port=="probe_out0" and not any(bits):
            continue
        need(all(bits), f"{label}: gap in {port}")
    if kind=="test":
        need(sum(pin["direction"]=="OUT" for pin in core["pins"])==1, f"{label}: command must be a single bus")
    return fields


def bus(label, bits, start, count, net, port=None):
    for i,full in enumerate(bits[start:start+count]):
        short = re.split(r"[/.]",full)[-1]
        need(re.fullmatch(re.escape(net)+r"(?:_\d+)?\["+str(i)+r"\](?:_\d+)?",short),
             f"{label}: expected {net}[{i}] at offset {start+i}, got {full}")
        if port is not None:
            for other in re.findall(r"(?:cmac_port|port_test|port_debug)\[(\d+)\]",full):
                need(int(other)==port, f"{label}: swapped source {full}")


def check_doc(doc):
    sets = doc["ltx_root"]["ltx_data"]
    need(len(sets)==1 and sets[0]["active"] is True, "inactive or ambiguous probe set")
    cores = sets[0]["debug_cores"]
    need(len(cores)==7 and len({c["name"] for c in cores})==7, "expect one hub, five VIOs and one JTAG AXI")
    hubs = [c for c in cores if c["name"]=="dbg_hub"]
    need(len(hubs)==1 and hubs[0]["type"]=="XSDB_V3" and int(hubs[0]["clk_input_freq_hz"])==125000000,
         "debug hub clock or type")
    slaves = [c for c in cores if c is not hubs[0]]
    need({c["core_location"]["slave_index"] for c in slaves}==set(range(6)) and
         all(c["core_location"]["user_chain"]==1 and c["core_location"]["bscan_switch_index"]==0
             for c in slaves), "debug chain")
    ids = [c["uuid"].lower() for c in slaves]
    need(len(set(ids))==6 and all(re.fullmatch("[0-9a-f]{32}",i) and int(i,16) for i in ids), "debug UUID")
    axi = [c for c in slaves if c["ipName"]=="jtag_axi"]
    need(len(axi)==1 and axi[0]["type"]=="XSDBS_V2" and axi[0]["spec"]=="labtools_xsdbslavelib_v2" and
         axi[0]["name"].endswith("board_inst/monitor/history"), "C4 read-only JTAG AXI window")
    vios = [c for c in slaves if c is not axi[0]]
    need(all(c["ipName"]=="vio" and c["type"]=="VIO_V2" for c in vios), "VIO type")
    ctrl = [c for c in vios if c["name"].endswith("board_inst/control_vio")]
    need(len(ctrl)==1, "board control VIO")
    control = bit_map(ctrl[0],"control")["probe_in0"]
    for i,v in enumerate(control[16:]):
        need("<const%d>" % ((0x1003>>i)&1) in v, "control signature bit "+str(16+i))
    for port in range(2):
        for kind,group in (("test","port_test"),("status","port_debug")):
            suffix = f"{group}[{port}].{kind}_vio"
            selected = [c for c in vios if c["name"].endswith(suffix)]
            need(len(selected)==1 and f"cmac_port[{port}].cmac_subsystem_inst/cmac_wrapper_inst/" in selected[0]["name"],
                 "expected correct C4 physical hierarchy for "+suffix)
            pins = bit_map(selected[0],kind)
            if kind=="test":
                bus(suffix,pins["probe_out0"],0,3,"command",port)
                bus(suffix,pins["probe_in0"],0,2,"link_lost",port)
                for start,width,name in [(0,33,"sent"),(33,33,"good"),(66,33,"bad"),(99,48,"tx_cycles")]:
                    bus(suffix,pins["probe_in1"],start,width,name,port)
            else:
                bus(suffix,pins["probe_in0"],32,48,"lane_sample",port)
                for start,name in [(128,"correct"),(160,"uncorrect"),(192,"good_count"),(224,"bad_count")]:
                    bus(suffix,pins["probe_in1"],start,32,name,port)
                bus(suffix,pins["probe_in2"],0,192,"fec_data",port)


