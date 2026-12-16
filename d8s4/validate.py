"""D8S4 checks using the public D8 timing, IP and bitstream validators."""
from collections import Counter
import copy
from hashlib import sha256
import json
import re
import sys
from types import SimpleNamespace

from prepare import ROOT, manifest

D8 = ROOT.parent / "d8/dual_x8"
sys.path.insert(0, str(D8))
from opt import ltx_check as lab
from phy import verify as phy

ID = "44385334"
IMAGE = "n6_" + ID + "_lab"
HISTORY = "mgmt/diagnostics/history"
need = lab.need
digest = lab.library("s4_sta", D8.parent / "c4impl/check.py").digest


def verify_tree(stage):
    expected = manifest()
    need(json.loads((stage / "manifest.json").read_bytes()) == expected, "Stale P13 manifest")
    for name, digest in expected["sha256"].items():
        need(sha256((stage / name).read_bytes()).hexdigest() == digest, "Stage changed: " + name)


def sources(stage):
    verify_tree(stage)
    phy.verify(stage, D8 / "phy/t1/pin_map.txt")
    lab.check_project(stage)
    ip=stage/'build/au45n/vivado_ip'
    lab.check_hosts(ip)
    lab.check_lab_ip(ip)
    xdc=(stage/"build/au45n/run_params.xdc").read_text()
    need(re.search(r'CONFIG.USERID\s+"?0x'+ID+r'\b',xdc,re.I), "wrong USERID")

def probes(doc):
    sets=doc['ltx_root']['ltx_data']
    need(len(sets)==1 and sets[0]['active'] is True, "LTX data")
    cores=sets[0]['debug_cores']
    pool=[c for c in cores if c['name']!='dbg_hub']
    need(len(cores)==8 and len(pool)==7 and len({c['name'] for c in cores})==8, "expected 5 VIOs, hub, 2 AXI")
    need({c['core_location']['slave_index'] for c in pool}==set(range(7)), "slave indices")
    ids=[c['uuid'].lower() for c in pool]
    need(len(set(ids))==7 and all(re.fullmatch('[a-f0-9]{32}',s) and int(s,16) for s in ids), "debug IDs")
    extra=[c for c in pool if c['name']==HISTORY]
    need(len(extra)==1,"missing SC JTAG AXI")
    sc=extra[0]
    loc=sc['core_location']
    need(sc['ipName']=='jtag_axi' and sc['type']=='XSDBS_V2' and sc['spec']=='labtools_xsdbslavelib_v2' and
         loc['user_chain']==1 and loc['bscan_switch_index']==0, "wrong GPR2 AXI")
    # Apply the unmodified legacy seven-core schema after projecting out the extra, validated core.
    old=copy.deepcopy(doc)
    oldcores=old['ltx_root']['ltx_data'][0]['debug_cores']
    oldcores.remove(sc)
    for c in oldcores:
        if c['name']!='dbg_hub' and c['core_location']['slave_index']>loc['slave_index']:
            c['core_location']['slave_index']-=1
    lab.check_doc(old)

def check_ltx(path,stage):
    need(path.parent==stage/'r4' and path.name==IMAGE+'.ltx', "unexpected probe file")
    lab.check_bit(path.with_suffix('.bit'),ID)
    data=path.read_bytes()
    probes(json.loads(data))
    return sha256(data).hexdigest()

def check_crossings(run):
    # D8S2 had five endpoint reset destinations and four CMAC destinations per port.
    allowed = Counter()
    for i in (0, 1):
        for name in ("adapter/tx_release", "local_reset", "epoch/mac_gate",
                     "c4_cfg_reset", "qdma_wrapper_inst/axil_startup"):
            allowed["CDC-10", f"cmac_port[{i}].ep/{name}/arststages_ff_reg[0]/CLR"] += 1
        prefix = (f"cmac_port[{i}].cmac_subsystem_inst/cmac_wrapper_inst/cmac_inst/inst/"
                  f"i_cmac_usplus_{i}_cmac_cdc_sync_")
        for direction in ("rx", "tx"):
            for kind, name in (("CDC-10", f"{direction}_reset_done_init_clk"),
                               ("CDC-11", f"core_drp_reset_{direction}_clk")):
                allowed[kind, prefix + name + "/s_out_d2_cdc_to_reg/D"] += 1
    lines = (run / "cdc_details.rpt").read_text(errors="replace").splitlines()
    found = Counter((line.split()[1], line.split()[-1]) for line in lines
                    if re.match(r"^\s*\d+\s+CDC-\d+\s+Critical\b", line))
    need(not (found - allowed), f"Review new CDC destinations: {found - allowed}")
    method = (run / "methodology.rpt").read_text(errors="replace")
    warnings = re.findall(r"^([\w-]+)#\d+ Critical Warning\s*$", method, re.M)
    pairs = re.findall(r"^The clocks (\S+) and (\S+) are related .*?no common node\.", method, re.M)
    known = Counter([("pcie_refclk", "pipe_clk_1"), ("pcie_refclk_arm", "pipe_clk"),
                     ("pcie_refclk_host1", "pipe_clk_2")])
    need(len(warnings) == len(pairs) and set(warnings) <= {"TIMING-7"}
         and not (Counter(pairs) - known), "Review new methodology or clock warnings")
    print(f"Review {sum(found.values())} critical CDC destinations and {len(pairs)} TIMING-7 pairs")


def review(run, export=False):
    log = (run / "run.log").read_text(errors="replace")
    for name in ("board_inst/monitor/history", HISTORY):
        need(log.count("trace_axi.dcp' for cell '" + name + "'") == 1, "Missing AXI: " + name)
    for marker in ("S4_PREOPT_NETLIST_OK", "D8S4_LINK_OK", "D8S4_ROUTE_DONE"):
        need(marker in log, "Missing " + marker)
    need("cms_subsystem_0.dcp" not in log, "Unexpected CMS instance")
    # Load a private module instance so the D8 command retains its own ID and probe schema.
    d8 = lab.library("s4_route", D8 / "check.py")
    d8.uid = ID
    d8.optical = SimpleNamespace(IMAGE=IMAGE, check_sources=sources, check_ltx=check_ltx)
    result = d8.offline(run, "run.log")
    check_crossings(run)
    if export:
        d8.artifact(run, result, False)
    return result["routed_sha256"]
