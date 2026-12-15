"""Offline D8/P9 stage, optical interlocks, VIO schema and bitstream identity checks."""
from hashlib import sha256
import argparse
from importlib.util import module_from_spec, spec_from_file_location
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
STAGE = ROOT / "p9"
IMAGE = "n6_4e364438_lab"


def library(name, path):
    spec = spec_from_file_location("_d8_" + name, path)
    mod = module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


base = library("schema", ROOT / "bench/ltx_check.py")
board_overlay = library("board", HERE / "apply.py")
check_bit = library("bit", ROOT / "c4impl/check.py").check_bit
need, expect, WIDTHS, check_doc = base.need, base.expect, base.WIDTHS, base.check_doc


def stage_path(path):
    return (STAGE if str(path).lower()=="p9" else Path(path)).resolve()


def clean(src):
    return re.sub(r"\s+", "", re.sub(r"//.*", "", src))


def check_board(board):
    # Check the actual decision, bit positions and atomic AXI snapshot.
    expect(board, clean(board_overlay.INTERLOCK), "inputwire[1:0]host_link,host_enable,",
           "always@(posedgeclk125)armed125<=!rst125&&(|arm125);assigntest_active=armed125;",
           "sn1000_vio_ctrlcontrol_vio(", "16'h1003,temperature,temperature_valid,locked,alive125,link125",
           "0:data=32'h4e364438;", "4:data=32'h12150130;",
           "8:data={24'h443853,isolation_held};", "28:data=32'habcdfed0;", "32:data=h0;", "36:data=h1;",
           ".f0(hz[0]),.f1(hz[1]),.isolation(isolation)", "trace_axihistory(", ".m_axi_bresp(2'b10)",
           "h0<=f0;h1<=f1;isolation_held<=isolation;", "window==26'd62499999", "assignhz[p]={1'b0,held,8'b0}",
           ".CLKOUT0_DIVIDE_F(12.0)", ".CLKFBOUT_MULT_F(5.0)",
           "arm_sync(.clk(clk125),.in(arm),.out(arm125))", "ctrl_reset(.clk(clk125),.rst(!locked),.out(rst125))")
    for target in ("assigntest_inhibit=", "isolation_held<=", "abort_sticky<=", "wire[7:0]isolation="):
        need(board.count(target)==1, f"ambiguous monitor source {target}")


def check_project(stage):
    xpr = ET.parse(stage/"build/au45n/open_nic_shell/open_nic_shell.xpr")
    fs = xpr.find(".//FileSet[@Name='sources_1']")
    need(fs is not None, "missing synthesis fileset")
    defines = {tag.get("Name") for tag in fs.iter("Verilog_Define")}
    need({"__synthesis__","__au45n__"} <= defines, "require AU45N synthesis branch")
    generics = {tag.get("Name"):tag.get("Val") for tag in fs.iter("Generic")}
    need(generics.get("NUM_CMAC_PORT")=="2" and generics.get("BUILD_TIMESTAMP")=="32'h12150130",
         "wrong CMAC count or timestamp")


def check_shell(top):
    expect(top, "wire[1:0]pcie_rstn_int,pcie_user_lnk_up,n6_data_active;",
           "n6_boardboard_inst(.sysclk_300_p(sysclk_300_p),.sysclk_300_n(sysclk_300_n),",
           ".temperature(n6_temperature),.tick(n6_tick),.alive(n6_alive),.link(n6_link)",
           ".host_link(pcie_user_lnk_up),.host_enable(n6_data_active),.test_inhibit(n6_test_inhibit)",
           ".arm(n6_arm),.clk125(n6_opt_clk),.rst125(n6_opt_rst),.test_active(n6_test_active)",
           "d8_managementmgmt(.clk125(n6_opt_clk),.rst125(n6_opt_rst),.temperature(n6_temperature)",
           "for(genvari=0;i<2;i=i+1)begin:cmac_port",
           "d8_endpoint#(.PORT(i),.PCIE_Y(1-i),.BUILD_TIMESTAMP(BUILD_TIMESTAMP)",
           ".pcie_refclk_p(pcie_refclk_p[i]),.pcie_refclk_n(pcie_refclk_n[i]),.pcie_rstn(pcie_rstn_int[0])",
           ".user_lnk_up(pcie_user_lnk_up[i])", ".n6_host_enabled(n6_data_active[i]),.test_active(n6_test_active)",
           "cmac_subsystem#(.CMAC_ID(i)", "cmac_subsystem_inst(",
           ".n6_arm_o(n6_arm[i]),.n6_tick_o(n6_tick[i]),.n6_alive_o(n6_alive[i]),.n6_link_o(n6_link[i])",
           ".n6_host_enabled(n6_data_active[i]),.n6_host_link(pcie_user_lnk_up[i]),.n6_test_inhibit(n6_test_inhibit)",
           ".n6_temperature(n6_temperature),.n6_opt_clk(n6_opt_clk),.n6_opt_rst(n6_opt_rst)",
           ".gt_refclk_p(qsfp_refclk_p[i]),.gt_refclk_n(qsfp_refclk_n[i])")
    for lane in ("rxp","rxn","txp","txn"):
        expect(top,f".pcie_{lane}(pcie_{lane}[8*i+:8])",f".gt_{lane}(qsfp_{lane}[4*i+:4])")


def check_host(board,top,sub,mac):
    check_board(board)
    check_shell(top)
    for name in ("n6_host_link","n6_host_enabled","n6_test_inhibit","n6_arm_o",
                 "n6_opt_clk","n6_opt_rst","n6_tick_o","n6_link_o","n6_alive_o"):
        expect(sub,f".{name}({name})")
    expect(mac, ".src_arst(n6_host_enabled),.dest_clk(mac_clk),.dest_arst(host_req)",
           ".src_in(n6_host_link),.dest_clk(mac_clk),.dest_out(host_link)",
           "block_sync(.src_clk(1'b0),.src_in(n6_test_inhibit),.dest_clk(mac_clk),.dest_out(test_block))",
           "if(native_rst||host_link||host_req||test_block)inhibit<=1;",
           "test_on<=!native_rst&&!inhibit&&!host_link&&!host_req&&!test_block&&command[1];",
           ".rst(native_rst||host_req||host_link||test_block)")


def check_endpoints(ep,qdma):
    expect(ep, "wirec4_link=user_lnk_up;", ".user_lnk_up(user_lnk_up)", "reglease=0;",
           "assignn6_host_enabled=c4_data_active;", "assignc4_data_active=lease;",
           "wirec4_test_active=test_active;", "c4_test_sync(.src_clk(1'b0),.src_in(c4_test_active),",
           "test_sync(.src_clk(1'b0),.src_in(c4_test_active),.dest_clk(axis_aclk),.dest_out(in_test))",
           "wirec4_test=c4_levels[3]||c4_cfg_test;", "c4_init_ok&&c4_link_up&&!c4_test&&!c4_fault",
           "if(!in_test&&!fault&&!dma_error&&link_up&&cooled")
    expect(qdma, "generateif(PORT==0)begin:lowerd8_host0qdma_inst(", "d8_host1qdma_inst(")
    need(qdma.count(".user_lnk_up(user_lnk_up)")==2, "both host links must report their actual QDMA level")


def check_management(data):
    expect(data, "moduled8_management(", "system_management_wizsystem_management_wiz_inst(",
           ".temp_out(temperature)", ".s_axi_aclk(clk125),.s_axi_aresetn(!rst125)",
           ".s_axi_awvalid(1'b0)", ".s_axi_wvalid(1'b0)", ".s_axi_arvalid(1'b0)",
           ".clk_in1(clk125),.resetn(!rst125),.clk_out1(clk50_raw),.locked(locked)",
           ".aclk_ctrl_0(clk50),.aresetn_ctrl_0(resetn)", ".s_axi_ctrl_0_awvalid(1'b0)",
           ".s_axi_ctrl_0_wvalid(1'b0)", ".s_axi_ctrl_0_arvalid(1'b0)")


def check_mac(mac,src,load):
    expect(mac, "wireclk125=n6_opt_clk;", ".probe_in0({30'd0,link_lost})",
           ".probe_in1({tx_cycles,bad,good,sent})", ".probe_out0(command)",
           "for(genvarp=CMAC_ID;p<CMAC_ID+1;p++)begin:port_test",
           "for(genvarp=CMAC_ID;p<CMAC_ID+1;p++)begin:port_debug",
           ".PORT(p!=0)", ".arm_rx(test_on)",
           ".start_tx(command[0]&&test_on)", ".local_test(command[2])", "assignn6_tick_o=ticks[6];",
           "assignn6_alive_o=ticks[23];", "assignn6_arm_o=command[1];", "assignn6_link_o=rx_status;",
           ".probe_in0({lane_sample,flags})",
           ".probe_in1({bad_count,good_count,uncorrect,correct,sent[31:0],32'd0,bad[31:0],good[31:0]})",
           ".probe_in2(fec_data)", "correct<=correct+32'(fec_corrected)", "good_count<=good_count+32'(rx_good)",
           "uncorrect<=uncorrect+32'(fec_uncorrected)", "bad_count<=bad_count+32'(bad_fcs)",
           "assignrx.tvalid=rx_valid_mac&&test_on;", "assigntx.tready=test_on&&can_push;")
    for name, expected in {'sn1000_optical_test.sv': '33eb5fd0a5a6595c5e34a0ab43150ec66cfa3ef95adcd2979bf996fdfee45283', 'fec_observer.sv': '9db1780f20a0f0339798f363178d81f9cd639caa4f5834cd62a9c798191f2a16', 'taxi_axis_if.sv': '58b988e42cb5fce5f521f9855814dd3de167e4e402d25e25b9fdda4daf7dc8db', 'taxi_sync_reset.sv': '78600aa03850fec3c922429dcb1974de2b5c706734abcbd468636e3520e94146', 'taxi_sync_signal.sv': '80a550c06e83c81faf1499b99123758d5edaa501d9e726d071df6a0758b24810'}.items():
        load(name)
        need(sha256((src/name).read_bytes()).hexdigest()==expected, "OPT7 dependency mismatch "+name)
    for sig, wire in (("stat_rx_total_good_packets","rx_good"), ("stat_rx_bad_fcs","bad_fcs"),
                      ("stat_rx_rsfec_corrected_cw_inc","fec_corrected"), ("stat_rx_rsfec_uncorrected_cw_inc","fec_uncorrected"),
                      ("stat_rx_rsfec_cw_inc","cw_inc"), ("tx_axis_tdata","out_data"), ("tx_axis_tuser","out_user"),
                      ("tx_axis_tvalid","tx_valid_mac"), ("tx_axis_tready","tx_ready_mac"),
                      ("tx_axis_tlast","out_last"), ("tx_axis_tkeep","out_keep"),
                      ("rx_axis_tdata","m_axis_rx_tdata"), ("rx_axis_tkeep","m_axis_rx_tkeep"),
                      ("rx_axis_tlast","m_axis_rx_tlast"), ("rx_axis_tuser","m_axis_rx_tuser_err"),
                      ("rx_axis_tvalid","rx_valid_mac"), ("stat_rx_status","rx_status"),
                      ("stat_rx_rsfec_lane_mapping","lane_map"), ("stat_rx_aligned","aligned"),
                      ("stat_rx_rsfec_hi_ser","lane_status[45]"), ("stat_rx_rsfec_lane_alignment_status","lane_status[44]"),
                      ("stat_rx_block_lock","lane_status[19:0]"), ("stat_rx_synced","lane_status[39:20]"),
                      ("stat_rx_internal_local_fault","lane_status[46]"), ("stat_rx_received_local_fault","lane_status[47]"),
                      ("ctl_tx_enable","1'b1"), ("ctl_rx_enable","1'b1"), ("sys_reset","sys_reset"),
                      ("ctl_tx_rsfec_enable","fec_enable"), ("ctl_rx_rsfec_enable","fec_enable"),
                      ("ctl_rx_rsfec_enable_correction","1'b1"), ("ctl_rx_rsfec_enable_indication","1'b1"),
                      ("gt_txusrclk2","mac_clk"), ("gt_loopback_in","{4{1'b0,near_loop}}"),
                      ("init_clk","clk125"), ("drp_clk","clk125")):
        need(mac.count(f".{sig}({wire})")==2, f"both CMACs must route {sig} to {wire}")


def check_lab_ip(ip):
    def config(name,key="component_parameters"):
        p = json.loads((ip/name/(name+".xci")).read_bytes())["ip_inst"]["parameters"][key]
        return {n: v[0]["value"] for n,v in p.items()}

    for kind, ipname in [("control","ctrl"),("test","optical"),("status","status")]:
        p = config(f"sn1000_vio_{ipname}")
        for direction in ("IN","OUT"):
            count = sum(k.startswith("probe_"+direction.lower()) for k in WIDTHS[kind])
            need(int(p[f"C_NUM_PROBE_{direction}"])==count, f"{kind} {direction} probe count")
        for port, width in WIDTHS[kind].items():
            need(int(p[f"C_{port.upper()}_WIDTH"])==width, f"{kind} {port} width")
        if kind != "status":
            need(int(p["C_PROBE_OUT0_INIT_VAL"],0)==(12 if kind=="control" else 0), kind+" idle state")
    axi = config("trace_axi")
    need([axi[k] for k in ("PROTOCOL","M_AXI_DATA_WIDTH","M_AXI_ID_WIDTH")]==["0","32","1"],"trace AXI interface")
    div = config("qdma_subsystem_clk_div")
    need(div["CLKOUT1_USED"]=="true" and div["USE_RESET"]=="false" and
         float(div["PRIM_IN_FREQ"])==250 and float(div["CLKOUT1_REQUESTED_OUT_FREQ"])==125,
         "QDMA AXI-Lite reset clock")
    cms = config("clk_wiz_50Mhz")
    need(cms["CLKOUT1_USED"]=="true" and cms["RESET_TYPE"]=="ACTIVE_LOW" and
         cms["USE_RESET"]=="true" and float(cms["PRIM_IN_FREQ"])==125 and
         float(cms["CLKOUT1_REQUESTED_OUT_FREQ"])==50, "independent CMS clock")
    for port in (0,1):
        cfg = config(f"cmac_usplus_{port}")
        need((cfg["NUM_LANES"],cfg["OPERATING_MODE"],cfg["CMAC_CAUI4_MODE"])==("4x25","Duplex","1"),
             f"CMAC{port} duplex CAUI-4")
        p = config(f"cmac_usplus_{port}", "model_parameters")
        for k,v in dict(C_LINE_RATE="25.78125", C_USER_INTERFACE="AXIS",
                C_TX_FRAME_CRC_CHECKING="Enable FCS Insertion", C_RX_FRAME_CRC_CHECKING="Enable FCS Stripping",
                C_RX_MAX_PACKET_LEN="9600", C_TX_IPG_VALUE="12", C_INCLUDE_RS_FEC="1",
                C_RS_FEC_TRANSCODE_BYPASS="0").items():
            need(p[k]==v, f"CMAC{port} {k}")
    name = "system_management_wiz"
    freq = config(name)["DCLK_FREQUENCY"]
    need(float(freq)==125 and float(config(name,"model_parameters")["C_DCLK_FREQUENCY"])==125,
         "SysMon XCI frequency")
    vhdl = (ip/name/(name+"_xadc_core_drp.vhd")).read_text()
    regs = re.sub(r"\s+", "", re.sub(r"--.*", "", vhdl)).upper()
    expect(regs, 'INIT_42=>X"1900"', "DCLK=>BUS2IP_CLK,")
    return freq


def check_hosts(ip):
    for number in (0,1):
        name=f"d8_host{number}"
        cfg=json.loads((ip/name/(name+".xci")).read_bytes())["ip_inst"]["parameters"]["component_parameters"]
        p={n:v[0]["value"] for n,v in cfg.items()}
        need((p["pl_link_cap_max_link_width"],p["pl_link_cap_max_link_speed"])==("X8","16.0_GT/s"), name+" link")
        need(p["pcie_blk_locn"]==f"PCIE4C_X0Y{1-number}" and p["select_quad"]==f"GTY_Quad_{227-2*number}",
             name+" location")
        need(p["axi_data_width"]=="512_bit" and float(p["axisten_freq"])==250, name+" 512-bit @ 250 MHz")
        need(p["pf0_device_id"]=="9048" and p["tl_pf_enable_reg"]=="1", name+" device ID or PF count")
        need([p[f"pf0_bar2_{k}_qdma"] for k in ("enabled","type","scale","size")]==
             ["true","AXI_Lite_Master","Megabytes","16"], name+" BAR2")


def check_rtl(stage=STAGE):
    stage=stage_path(stage)
    manifest=json.loads((stage/"manifest.json").read_bytes())
    need(manifest.get("userid","").lower()=="0x4e364438" and
         str(manifest.get("timestamp","")).lower().removeprefix("0x")=="12150130" and
         all(manifest.get(k) is True for k in ("d8","lab_clock","isolated_reset","arm_local_bar")) and
         manifest.get("c4") is False and manifest.get("host_x8")==2, "wrong D8 stage")
    src=stage/"src"

    def load(rel):
        data=(src/rel).read_bytes()
        need(sha256(data).hexdigest()==manifest["sha256"][f"src/{rel}"], "stale source "+rel)
        return clean(data.decode("ascii"))

    mac=load("cmac_subsystem/cmac_subsystem_cmac_wrapper.sv")
    check_host(load("n6_board.sv"),load("open_nic_shell.sv"),load("cmac_subsystem/cmac_subsystem.sv"),mac)
    check_endpoints(load("utility/d8_endpoint.sv"),load("utility/d8_qdma.sv"))
    check_management(load("d8_management.sv"))
    check_mac(mac,src,load)


def check_sources(stage=STAGE):
    stage=stage_path(stage)
    check_rtl(stage)
    check_project(stage)
    ip=stage/"build/au45n/vivado_ip"
    check_hosts(ip)
    return check_lab_ip(ip)


def check_ltx(path,stage=None):
    path=Path(path).resolve()
    if path.is_dir():
        path /= IMAGE+".ltx"
    need(path.name==IMAGE+".ltx", "expected D8 LTX filename")
    for owner in path.parents:
        if owner.parent==ROOT and re.fullmatch(r"p\d+",owner.name):
            need(owner==stage_path(stage or STAGE), "wrong stage for LTX")
            break
    # VIO topology is intentionally retained across C4 and D8. The LTX
    # itself has no USERCODE. Require the companion bit and its header.
    check_bit(path.with_suffix(".bit"),"4e364438")
    data=path.read_bytes()
    check_doc(json.loads(data))
    return sha256(data).hexdigest()


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path",type=Path,nargs="?",help="D8 LTX or run directory")
    parser.add_argument("--stage",type=stage_path,default=STAGE)
    parser.add_argument("--sources-only",action="store_true")
    parser.add_argument("--rtl-only",action="store_true",help="preflight manifest and RTL before IP generation")
    args=parser.parse_args()
    if args.rtl_only:
        if args.path or args.sources_only:
            parser.error("--rtl-only cannot verify an IP set or LTX")
        check_rtl(args.stage)
        print(f"N6_D8_RTL_PREFLIGHT_PASS stage={args.stage.name}")
        raise SystemExit(0)
    if not args.sources_only and args.path is None:
        parser.error("supply the D8 LTX or select --sources-only")
    freq=check_sources(args.stage)
    print(f"N6_D8_OPTICAL_RTL_PASS stage={args.stage.name} SysMon DCLK={freq} MHz")
    if not args.sources_only:
        print("N6_D8_LTX_PASS",check_ltx(args.path,args.stage))

