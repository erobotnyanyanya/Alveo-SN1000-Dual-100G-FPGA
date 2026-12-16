"""Generate two test-only QDMA shells with the checked IP's precise port list."""
from pathlib import Path
import json
import re
import sys


stage, sim = map(Path, sys.argv[1:])
products = stage / "build/au45n/vivado_ip"


def check_xci(xci, expected):
    config = json.loads(xci.read_text())["ip_inst"]["parameters"]
    for group, values in expected.items():
        for k, v in values.items():
            actual = config[group][k][0]["value"]
            if actual != v:
                raise ValueError(f"{xci.name} {group}.{k}: expected {v}, found {actual}")


dst = stage / "src/utility"
wrapper = (dst / "d8_qdma.sv").read_text()
models = ["\x60timescale 1ns/1ps"]
for p in (0,1):
    y = 1-p
    inst = products / f"d8_host{p}"
    ip = inst / "synth" / f"d8_host{p}.sv"
    check_xci(inst / f"d8_host{p}.xci", {
        "component_parameters": {
            "tl_pf_enable_reg": "1", "flr_enable": "false",
            "pcie_blk_locn": f"PCIE4C_X0Y{y}", "num_queues": "512",
            "axisten_freq": "250", "pl_link_cap_max_link_speed": "16.0_GT/s",
            "pl_link_cap_max_link_width": "X8", "axi_data_width": "512_bit",
        },
        "model_parameters": {
            "PF0_DEVICE_ID":"0x9048", "PF1_ENABLED":"0", "PF2_ENABLED":"0",
            "PF3_ENABLED":"0", "FLR_ENABLE":"FALSE",
        },
    })
    check_xci(inst / "ip_0" / f"d8_host{p}_pcie4c_ip.xci", {
        "component_parameters": {
            "PF0_DEV_CAP_FUNCTION_LEVEL_RESET_CAPABLE":"false", "TL_PF_ENABLE_REG":"1",
        },
        "model_parameters": {
            "PF0_DEV_CAP_FUNCTION_LEVEL_RESET_CAPABLE":"FALSE", "TL_PF_ENABLE_REG":"0",
        },
    })
    print(f"PORT {p} PF0 only, FLR disabled, Gen4 x8, source {ip}")
    ports = re.findall(r"^(input|output) wire (\[.*?\] )?(\w+);",ip.read_text(),re.M)
    instance = wrapper.split(f"d8_host{p} qdma_inst (")[1].split(");")[0]
    connected = set(re.findall(r"^\s+\.(\w+)\s*\(",instance,re.M))
    if len(ports) != 152 or connected != {k for _,_,k in ports}:
        raise ValueError(f"Incorrect IP boundary {ip}, pins {len(ports)}")
    path = f"d8_tb.p{p}."
    signals = {
        "axi_aclk":"host_clk",
        "axi_aresetn":"rstn",
        "user_lnk_up":"link",
        "phy_ready":"link",
        "s_axis_c2h_tready":"rx_ready",
        "s_axis_c2h_cmpt_tready":"cpl_ready",
        "m_axis_h2c_tvalid":"tx_valid",
        "m_axis_h2c_tdata":"tx_data",
        "m_axis_h2c_tlast":"tx_last",
        "m_axis_h2c_tuser_qid":"tx_qid",
        "m_axis_h2c_tuser_mdata":"tx_size",
        "m_axis_h2c_tuser_mty":"tx_mty",
        "qsts_out_op":"qsts_op",
        "qsts_out_data":"qsts_data",
        "qsts_out_port_id":"qsts_port",
        "qsts_out_qid":"qsts_qid",
        "qsts_out_vld":"qsts_vld",
        "axis_c2h_status_valid":"status_valid",
        "axis_c2h_status_drop":"dropping",
        "axis_c2h_status_error":"status_error",
    }
    for name in "arvalid araddr rready awvalid awaddr wvalid wstrb wdata bready".split():
        signals["m_axil_"+name] = name
    models += [f"module d8_host{p} (",",\n".join(f"{dr} wire {w}{k}" for dr,w,k in ports),");"]
    for dr,w,k in ports:
        if dr == "output":
            sig = path+signals[k] if k in signals else "'0"
            models.append(f"assign {k}={sig};")
    models.append('always @(posedge axi_aclk) if (axi_aresetn && qsts_out_vld && qsts_out_rdy!==1) $fatal(1,"QSTS ready low");')
    models.append("endmodule")
(sim/"qdma_models.sv").write_text("\n".join(models)+"\n")
print(f"D8_STAGE_PASS 2x152 IP pins, checked P13 products, source {stage.name}")
