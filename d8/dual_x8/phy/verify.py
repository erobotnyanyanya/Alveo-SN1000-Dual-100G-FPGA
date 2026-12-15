from hashlib import sha256
"""Verify generated D8 QDMA XCIs, child placement constraints and board pin order."""
from pathlib import Path
from argparse import ArgumentParser
import json
import re


HERE = Path(__file__).resolve().parent
XDC = Path("constr/au45n")
VIVADO_IP = Path("src/qdma_subsystem/vivado_ip")


def require(ok, why):
    if not ok:
        raise ValueError(why)


def load(path, kind):
    ip = json.loads(path.read_text())["ip_inst"]
    require(ip["xci_name"] == path.stem and ip["component_reference"] == "xilinx.com:ip:" + kind,
            f"Wrong XCI at {path}")
    return ip


def expect(ip, group="component_parameters", **expected):
    values = ip["parameters"][group]
    for key, value in expected.items():
        actual = values[key][0]["value"]
        require(actual == str(value), f"{ip['xci_name']}.{group}.{key}={actual}, expected {value}")


def verify_ip(root, i, wrapper=None):
    arm = i == 2
    name = "qdma_no_sriov_1" if arm else f"d8_host{i}"
    y = (1, 0, 2)[i]
    pf_count = 2 if arm else 1
    ip = root / name
    child = ip / "ip_0"
    qdma = load(ip / f"{name}.xci", "qdma:5.1")
    pcie = load(child / f"{name}_pcie4c_ip.xci", "pcie4c_uscale_plus:1.0")
    gt = load(child / "ip_0" / f"{name}_pcie4c_ip_gt.xci", "gtwizard_ultrascale:1.7")
    expect(qdma, pcie_blk_locn=f"PCIE4C_X0Y{y}", pl_link_cap_max_link_width="X8",
           pl_link_cap_max_link_speed="16.0_GT/s", disable_gt_loc=str(arm).lower(),
           axi_data_width="512_bit", axisten_freq=250, dma_reset_source_sel="Phy_Ready",
           dma_intf_sel_qdma="AXI_Stream_with_Completion", tl_pf_enable_reg=pf_count,
           en_axi_mm_qdma="false", num_queues=512, pf0_bar2_type_qdma="AXI_Lite_Master")
    expect(qdma, "model_parameters", AXI_DATA_WIDTH=512, C_MAX_NUM_QUEUE=512,
           PF1_ENABLED=int(arm), PF2_ENABLED=0, PF3_ENABLED=0,
           PF0_VENDOR_ID="0x10EE", PF0_DEVICE_ID="0x9048", PF0_BAR2_CONTROL="0x6",
           PF0_BAR2_APERTURE_SIZE="0x11")
    expect(pcie, PL_LINK_CAP_MAX_LINK_WIDTH="X8", PL_LINK_CAP_MAX_LINK_SPEED="16.0_GT/s",
           pcie_blk_locn=f"X0Y{y}", axisten_if_width="512_bit", TL_PF_ENABLE_REG=pf_count,
           pf0_bar2_enabled="true", pf0_bar2_64bit="true", pf0_bar2_size=16,
           pf0_bar2_prefetchable="false", pf0_bar2_scale="Megabytes")
    # Child model encodes count minus one, even though customization uses the count.
    expect(pcie, "model_parameters", TL_PF_ENABLE_REG=pf_count - 1,
           PF0_VENDOR_ID="0x10EE", PF0_DEVICE_ID="0x9048", PF0_BAR2_CONTROL="0x6",
           PF0_BAR2_APERTURE_SIZE="0x011")
    expect(gt, TX_REFCLK_FREQUENCY=100, RX_REFCLK_FREQUENCY=100, PCIE_GEN4_EIOS="true")
    if not arm and wrapper is not None:
        block = re.findall(rf"\b{name}\s+qdma_inst\s*\((.*?)\);", wrapper, re.S)
        require(len(block) == 1, f"expected one {name} instantiation")
        connections = re.findall(r"\.(\w+)\s*\(", block[0])
        expected = set(qdma["boundary"]["ports"])
        require(len(connections) == len(expected) and set(connections) == expected,
                f"{name} mismatched ports {set(connections) ^ expected} or repeated connection")
    for signal, width in (("pci_exp_txp", 8), ("pci_exp_txn", 8), ("pci_exp_rxp", 8),
                          ("pci_exp_rxn", 8), ("m_axis_h2c_tdata", 512),
                          ("s_axis_c2h_tdata", 512), ("s_axis_c2h_cmpt_tdata", 512)):
        p = qdma["boundary"]["ports"][signal][0]
        require(p["size_left"] == str(width-1) and p["size_right"] == "0", f"{name}.{signal}")
    xdc_files = sorted(ip.rglob("*.xdc"))
    xdc = "\n".join(path.read_text() for path in xdc_files)
    blocks = re.findall(r"(?m)^set_property\s+LOC\s+PCIE4CE4_X0Y(\d+)\s", xdc)
    require(blocks == [str(y)], f"{name} PCIe LOC {blocks}")
    gty = re.findall(r"(?m)^set_property\s+LOC\s+GTYE4_CHANNEL_X0Y(\d+)\b(.*)", xdc)
    if arm:
        require(not gty, f"Arm should be pinned solely by package pins, got {gty}")
    else:
        expect(qdma, select_quad=f"GTY_Quad_{227-2*i}", en_gt_selection=str(i == 1).lower())
        expect(pcie, "model_parameters", PF0_CLASS_CODE="0x028000")
        channels = list(range(15-8*i, 7-8*i, -1))
        expect(gt, CHANNEL_ENABLE=" ".join(f"X0Y{n}" for n in channels),
               TX_MASTER_CHANNEL=f"X0Y{channels[0]}", RX_MASTER_CHANNEL=f"X0Y{channels[0]}")
        require(sorted(int(n) for n, _ in gty) == channels[::-1], f"{name} GT LOC {gty}")
        for n, path in gty:
            quad, lane = divmod(int(n), 4)
            require(f"gen_channel_container[{quad}]" in path and
                    f"gen_gtye4_channel_inst[{lane}]" in path, f"{name} wrong channel {n}")
        wizard = (child / "source" / f"{name}_pcie4c_ip_gtwizard_top.v").read_text()
        wizard = re.sub(r"\s+", "", wizard)
        for pol in "pn":
            for lhs, rhs in ((f"gtyrx{pol}_in", f"GT_RX{pol.upper()}"),
                             (f"GT_TX{pol.upper()}", f"gtytx{pol}_out")):
                order = ",".join(f"{rhs}[{n}]" for n in range(8))
                require(f"assign{lhs}={{{order}}};" in wizard, f"{name} lane order for {lhs}")
    print(f"PASS {name} PCIE4CE4_X0Y{y} Gen4 x8, PFs={pf_count}, 512b 250MHz, "
          f"BAR2=16MiB, GT LOCs={len(gty)}")


def verify_board(stage, pinmap):
    xdc = stage / XDC
    ports = re.findall(r'(?m)^set_property PACKAGE_PIN\s+(\w+)\s+\[get_ports\s+[{" ]*'
                       r'(pcie_\w+\[\d+\])', (xdc / "pins.xdc").read_text())
    pins = {port: ball for ball, port in ports}
    require(len(set(pins.values())) == len(pins) == len(ports) == 88, "missing or duplicate PCIe pins")
    require(sha256((xdc/"pins.xdc").read_bytes()).hexdigest()=="ceee0918e2feb6a4e6a4030d9ebafa1b7e4b6fb96d12c8525f909d6fa42c249c", "P9 constraints changed")
    package = {}
    if pinmap:
        for line in pinmap.read_text().splitlines():
            ball, fn, site = line.split()
            package[ball] = site

    def pin(port, site):
        ball = pins[port]

        if pinmap:
            require(package[ball] == site, f"{port} on {ball}: {package[ball]}, expected {site}")

    pin("pcie_rstn[0]", "IOB_X0Y103")
    pin("pcie_rstn[1]", "IOB_X0Y100")
    timing = (xdc / "timing.xdc").read_text()
    for i in range(3):
        for pol in "pn":
            pin(f"pcie_refclk_{pol}[{i}]",
                f"GTYE4_COMMON_X0Y{[3, 1, 4][i]}")
        clock = ["pcie_refclk", "pcie_refclk_host1", "pcie_refclk_arm"][i]
        require(timing.count(f"create_clock -period 10.000 -name {clock} [get_ports pcie_refclk_p[{i}]]") == 1,
                f"missing refclk {i}")
    for n in range(24):
        for direction in ["rx", "tx"]:
            for pol in ("pn" if n < 16 else "p"):
                port = f"pcie_{direction}{pol}[{n}]"
                if n < 16:
                    pin(port, f"GTYE4_CHANNEL_X0Y{15-n}")
                else:
                    pin(port, f"GTYE4_CHANNEL_X0Y{n}")
    print(f"PASS 88 physical pin constraints, slot 0..15 and Arm 16..23, refclks, PERST, "
          f"Vivado package cross-check={pinmap is not None}")


def verify(stage, pinmap=None):
    stage = Path(stage).resolve()
    products = stage / "build/au45n/vivado_ip"
    if not products.exists():
        products = stage / "ip"
    if pinmap is None and (stage / "pin_map.txt").is_file():
        pinmap = stage / "pin_map.txt"
    require(not (products / "qdma_no_sriov").exists(), "stale unsplit x16 IP")
    arm = VIVADO_IP / "qdma_no_sriov_1_au45n.tcl"
    require(sha256((stage / arm).read_bytes()).hexdigest()=="cd504e929c1c4dae9332ea560a481e6725731cb2b527664064e7b6ec8653cccf", "Arm Tcl changed")
    wrapper = stage / "src/utility/d8_qdma.sv"
    rtl = wrapper.read_text() if wrapper.is_file() else None
    for i in range(3):
        verify_ip(products, i, rtl)
    verify_board(stage, pinmap)


if __name__ == "__main__":
    parser = ArgumentParser()
    parser.add_argument("stage", type=Path)
    parser.add_argument("--pinmap", type=Path)
    opts = parser.parse_args()
    verify(opts.stage, opts.pinmap)

