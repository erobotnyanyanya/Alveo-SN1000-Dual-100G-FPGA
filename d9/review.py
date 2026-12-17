"""Report Packet Fabric topology and unresolved implementation checks. No device I/O."""
import hashlib
import json
import re
import runpy
from pathlib import Path
from collections import Counter

HERE = Path(__file__).resolve().parent
AUDIT = runpy.run_path(str(HERE / "audit.py"))
ROLES = ("d8_host0", "d8_host1", "qdma_no_sriov_1")


def topology(folder):
    endpoints = {}
    for stem in ROLES:
        path = folder / "build/au45n/vivado_ip" / stem / (stem + ".xci")
        doc = json.loads(path.read_text(encoding="utf8"))["ip_inst"]
        params = doc["parameters"]
        def read(key, kind="component_parameters"):
            return params[kind][key][0]["value"]
        def model(key):
            return read(key, "model_parameters")
        count = int(read("tl_pf_enable_reg"))
        if doc["xci_name"] != stem or count not in (1, 2) or int(model("PF1_ENABLED")) != count - 1:
            raise ValueError("unexpected PF configuration in " + stem)
        if read("device_port_type") != "PCI_Express_Endpoint_device":
            raise ValueError("expected PCIe endpoint in " + stem)
        endpoints[stem] = {
            "location": read("pcie_blk_locn"), "max_ip_speed": read("pl_link_cap_max_link_speed"),
            "width": read("pl_link_cap_max_link_width"),
            "devices": [model(f"PF{i}_DEVICE_ID") for i in range(count)],
        }
    return endpoints


def findings(folder, run):
    problems = []
    result = {"build":folder.name, "route":run.name, "blocked_by":problems}
    def report(name):
        return (run/name).read_text(encoding="utf8", errors="replace")
    try:
        result["endpoint_capabilities"] = topology(folder)
    except (OSError, KeyError, ValueError, IndexError) as err:
        problems.append("IP configuration missing or inconsistent: " + str(err))
    if not (run / "audit.log").is_file():
        problems.append("post-route audit not available")
        return result
    warnings = Counter()
    # A physical-only pass inherits all warnings from its input implementation.
    logs = [folder/"project.log", folder/"synth.log"]
    if run.name == "r6":
        logs.append(folder/"r4/run.log")
    for path in (*logs, run/"run.log",run/"audit.log"):
        if not path.is_file():
            problems.append("missing " + path.name)
            continue
        with path.open(encoding="utf8", errors="replace") as stream:
            for line in stream:
                if line.startswith(("CRITICAL WARNING:", "ERROR:")):
                    prefix, bracket, _ = line.partition("]")
                    warnings[(prefix + bracket).strip()[:90]] += 1
    if warnings:
        result["vivado_messages"] = warnings
        problems.append("Vivado critical warnings or errors")
    for flag in (False, True):
        try:
            result["reopened" if flag else "routed"] = AUDIT["timing"](run,flag)
        except (ValueError,OSError) as err:
            problems.append(("reopened" if flag else "routed") + " " + str(err))
    if result.get("routed") != result.get("reopened"):
        problems.append("checkpoint reports differ")
    try:
        method = report("methodology.rpt")
        if "Checks found:" not in method:
            problems.append("methodology summary absent")
        issues = re.findall(r"^\|\s*([\w-]+)\s*\|\s*(?:Critical Warning|Error)\s*\|[^|]+\|\s*(\d+)",method,re.M|re.I)
        if issues:
            result["methodology"] = dict(issues)
            problems.append("methodology critical warnings or errors")
        cdc = AUDIT["critical"](run)[0]
        result["cdc_critical"] = cdc
        if "CDC Report" not in report("cdc_details.rpt") or cdc["reported"] or cdc["listed"]:
            problems.append("CDC report absent or unresolved critical crossings")
        checks = dict(re.findall(r"checking (\w+) \((\d+)\)",report("restored_check.rpt")))
        expected = {"no_clock","unconstrained_internal_endpoints","no_input_delay","no_output_delay","multiple_clock","loops"}
        if not expected.issubset(checks):
            problems.append("check_timing report incomplete")
        result["timing_checks"] = {k:int(v) for k,v in checks.items() if int(v)}
        if result["timing_checks"]:
            problems.append("review clock and I/O constraints")
        audit = report("audit.log")
        digest = re.search(r"^D9_AUDIT_DONE ([a-f0-9]{64})\s*$",audit,re.M)
        if not digest or ("S3_REOPEN " + digest[1]) not in audit:
            problems.append("fresh checkpoint audit did not pass")
        else:
            with (run/"routed.dcp").open("rb") as f:
                if hashlib.file_digest(f,"sha256").hexdigest()!=digest[1]:
                    problems.append("checkpoint changed since audit")
    except (OSError,ValueError) as err:
        problems.append("incomplete audit " + str(err))
    return result
