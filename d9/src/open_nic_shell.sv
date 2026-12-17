// U45N D9 switch. Direct host paths remain the default.
// NUM_QDMA denotes the two host slots for compatibility with OpenNIC's flow.
`timescale 1ns/1ps
`default_nettype none
module open_nic_shell #(
    parameter [31:0] BUILD_TIMESTAMP=32'h12150130,
    parameter int MIN_PKT_LEN=64, MAX_PKT_LEN=1518, USE_PHYS_FUNC=1,
                  NUM_PHYS_FUNC=2, NUM_QUEUE=512, NUM_QDMA=2, NUM_CMAC_PORT=2
) (
    input wire sysclk_300_p,sysclk_300_n,
    input wire [1:0] satellite_gpio,
    input wire satellite_uart_0_rxd,
    output wire satellite_uart_0_txd,
    input wire [23:0] pcie_rxp,pcie_rxn,
    output wire [23:0] pcie_txp,pcie_txn,
    input wire [2:0] pcie_refclk_p,pcie_refclk_n,
    input wire [1:0] pcie_rstn,
    input wire [7:0] qsfp_rxp,qsfp_rxn,
    output wire [7:0] qsfp_txp,qsfp_txn,
    input wire dual0_gt_ref_clk_p,dual0_gt_ref_clk_n,dual1_gt_ref_clk_p,dual1_gt_ref_clk_n,
    input wire [1:0] qsfp_refclk_p,qsfp_refclk_n
);
    wire [1:0] pcie_rstn_int, pcie_user_lnk_up, n6_data_active;
    wire [1:0] n6_arm,n6_tick,n6_alive,n6_link;
    wire n6_opt_clk,n6_opt_rst,n6_test_active,n6_test_inhibit;
    wire [9:0] n6_temperature;
    wire s3_ready, s3_guard, s3_measure, s3_pulse;
    wire [255:0] s3_data[0:1];
    wire [1:0] s3_valid, s3_rx, s3_tx, s3_lock;
    IBUF slot_reset (.I(pcie_rstn[0]),.O(pcie_rstn_int[0]));
    IBUF arm_reset (.I(pcie_rstn[1]),.O(pcie_rstn_int[1]));
    wire fabric_clk,fabric_qualified,fabric_start,fabric_request,arm_grant,arm_enabled,arm_clk,arm_resetn;
    wire [1:0] fabric_live,fabric_mode,fabric_ticks,drop;
    wire [9:0] fabric_command;
    wire [2:0] s_valid,s_ready,s_last,m_valid,m_ready,m_last,live_sync;
    wire [2:0][511:0] s_data,m_data;
    wire [2:0][63:0] s_keep,m_keep;
    wire [2:0][15:0] s_size,m_size;
    wire [255:0] counters;
    wire tripped,permit,arm_ready,arm_ok,heartbeat;
    d9_watch watchdog(.board_clk(n6_opt_clk),.board_reset(n6_opt_rst),
        .arm_clk(arm_clk),.arm_resetn(arm_resetn),.arm_ok(arm_ok),
        .arm_ready(arm_ready),.heartbeat(heartbeat));
    (* KEEP = "TRUE" *) wire [1:0] axis_aclk, cmac_clk;
    // Fabric live includes CMAC status and local ownership. Latch each
    // bit in its own source clock before crossing to the board domain.
    for(genvar port=0; port<2; port++) begin: live_sources
        xpm_cdc_single #(.SRC_INPUT_REG(1),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
            live_bridge(.src_clk(cmac_clk[port]),.src_in(fabric_live[port]),
                        .dest_clk(n6_opt_clk),.dest_out(live_sync[port]));
    end
    xpm_cdc_single #(.SRC_INPUT_REG(0),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
        arm_live_bridge(.src_clk(1'b0),.src_in(arm_enabled),
                        .dest_clk(n6_opt_clk),.dest_out(live_sync[2]));
    wire clocks_ok,armed_n,run;
    wire [1:0] mode_q;
    // Statically share the existing CMAC1 clock. No mux and no new BUFG.
    assign fabric_clk=cmac_clk[1];
    d9_gate policy(.clocks_ok(clocks_ok),.clk(n6_opt_clk),.rst(n6_opt_rst),.command(fabric_command),
        .qualified(fabric_qualified),.live(live_sync[1:0]),.arm_enabled(live_sync[2]),.arm_ready(arm_ready),
        .request(fabric_request),.grant(arm_grant),.start(fabric_start),.mode(fabric_mode),.tripped(tripped));
    d9_clock_guard control(.board_clk(n6_opt_clk),.board_reset(n6_opt_rst),
        .ticks(fabric_ticks),.fabric_clk(fabric_clk),.start(fabric_start),.mode(fabric_mode),
        .clocks_ok(clocks_ok),.permit(permit),.armed_n(armed_n),.run(run),.mode_q(mode_q));
    d9_switch fabric(.clk(fabric_clk),.rst(!run),.mode(mode_q),.*);
    wire [7:0] changes={drop,m_valid & m_ready & m_last,s_valid & s_ready & s_last};
    for(genvar j=0;j<8;j++) begin: accounting
        reg [31:0] frames=0;
        reg increment=0;
        always @(posedge fabric_clk) begin
            increment<=run && changes[j];
            if(increment) frames<=frames+1'b1;
        end
        xpm_cdc_gray #(.WIDTH(32),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),.REG_OUTPUT(1))
            sync(.src_clk(fabric_clk),.src_in_bin(frames),.dest_clk(n6_opt_clk),
                 .dest_out_bin(counters[j*32+:32]));
    end
    wire [31:0] fabric_status={20'h44394,heartbeat,arm_ready,(fabric_qualified && clocks_ok),tripped,live_sync,
                               arm_grant,fabric_request,fabric_start,fabric_mode};
    wire av,al,ar,bv,bl,br;
    wire [511:0] ad,bd;
    wire [63:0] ak,bk;
    wire [15:0] an,bn;
    // Both FIFOs see one registered lease. A short Arm reset must revoke
    // it even with a stopped Arm clock. Release only in the fabric domain.
    wire lease_reset_n, arm_permit_n, lease_enabled;
    assign lease_reset_n=arm_permit_n && armed_n;
    xpm_cdc_async_rst #(.DEST_SYNC_FF(5),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
        lease_reset_sync(.src_arst(arm_resetn),.dest_clk(fabric_clk),.dest_arst(arm_permit_n));
    xpm_cdc_single #(.SRC_INPUT_REG(0),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
        lease_enable_sync(.src_clk(1'b0),.src_in(arm_enabled),
                          .dest_clk(fabric_clk),.dest_out(lease_enabled));
    // The board policy proves Arm eligibility before issuing permit.
    // Never re-open in the same run if the endpoint vanishes and returns.
    reg lease_epoch=0;
    (* DONT_TOUCH="TRUE" *) reg lease_arm=0;
    always @(posedge fabric_clk or negedge lease_reset_n) begin
        if(!lease_reset_n) begin
            lease_epoch<=0;
            lease_arm<=0;
        end else begin
            if(!run) lease_epoch<=1;
            else if(!permit || mode_q!=2'd3 || !lease_enabled) lease_epoch<=0;
            lease_arm<=lease_epoch && run && permit && mode_q==2'd3 && lease_enabled;
        end
    end
    d9_crossing arm_ingress(.lease(lease_arm),.src(arm_clk),.dst(fabric_clk),
        .sv(av),.sl(al),.sr(ar),.sd(ad),.sk(ak),.sn(an),
        .mv(s_valid[2]),.ml(s_last[2]),.mr(s_ready[2]),.md(s_data[2]),.mk(s_keep[2]),.mn(s_size[2]));
    d9_crossing arm_egress(.lease(lease_arm),.src(fabric_clk),.dst(arm_clk),
        .sv(m_valid[2]),.sl(m_last[2]),.sr(m_ready[2]),.sd(m_data[2]),.sk(m_keep[2]),.sn(m_size[2]),
        .mv(bv),.ml(bl),.mr(br),.md(bd),.mk(bk),.mn(bn));
    d9_arm arm_inst (
        .grant_async(arm_grant),.axis_clk(arm_clk),.axis_resetn(arm_resetn),.enabled(arm_enabled),.ready_for_grant(arm_ok),
        .tx_valid(av),.tx_last(al),.tx_ready(ar),.tx_data(ad),.tx_keep(ak),.tx_size(an),
        .rx_valid(bv),.rx_last(bl),.rx_ready(br),.rx_data(bd),.rx_keep(bk),.rx_size(bn),
        .rxp(pcie_rxp[23:16]),.rxn(pcie_rxn[23:16]),
        .txp(pcie_txp[23:16]),.txn(pcie_txn[23:16]),
        .refp(pcie_refclk_p[2]),.refn(pcie_refclk_n[2]),.perst_n(pcie_rstn_int[1]));
    n6_board board_inst (
        .fabric_ticks(fabric_ticks),.fabric_qualified(fabric_qualified),.fabric_command(fabric_command),
        .fabric_status(fabric_status),.counters(counters),
        .s3_ready(s3_ready),.s3_guard(s3_guard),.s3_measure(s3_measure),.s3_pulse(s3_pulse),
        .s3_valid(s3_valid[0]),.s3_data(s3_data[0]),.s3_rx(s3_rx[0]),.s3_tx(s3_tx[0]),
        .s3_lock(s3_lock),.sysclk_300_p(sysclk_300_p),.sysclk_300_n(sysclk_300_n),
        .temperature(n6_temperature),.tick(n6_tick),.alive(n6_alive),.link(n6_link),
        .host_link(pcie_user_lnk_up),.host_enable(n6_data_active),.test_inhibit(n6_test_inhibit),
        .arm(n6_arm),.clk125(n6_opt_clk),.rst125(n6_opt_rst),.test_active(n6_test_active));
    d8_management mgmt (.s3_ready(s3_ready),
        .clk125(n6_opt_clk),.rst125(n6_opt_rst),.temperature(n6_temperature),
        .satellite_gpio(satellite_gpio),.rxd(satellite_uart_0_rxd),.txd(satellite_uart_0_txd));

    // Preserve both independent clock pairs at the timing.xdc scope.

    for (genvar i=0;i<2;i=i+1) begin : cmac_port
        wire axil_aclk,cmac_mod_rstn,cmac_rst_done,c4_mac_lease,c4_mac_sent;
        wire m_axis_cmac_tx_tvalid,m_axis_cmac_tx_tlast,m_axis_cmac_tx_tuser_err,m_axis_cmac_tx_tready;
        wire s_axis_cmac_rx_tvalid,s_axis_cmac_rx_tlast,s_axis_cmac_rx_tuser_err;
        wire [511:0] m_axis_cmac_tx_tdata,s_axis_cmac_rx_tdata;
        wire [63:0] m_axis_cmac_tx_tkeep,s_axis_cmac_rx_tkeep;
        wire m_axil_cmac_awvalid,m_axil_cmac_wvalid,m_axil_cmac_bready;
        wire [31:0] m_axil_cmac_awaddr,m_axil_cmac_wdata;
        wire m_axil_cmac_awready,m_axil_cmac_wready,m_axil_cmac_bvalid;
        wire [1:0] m_axil_cmac_bresp,m_axil_cmac_rresp;
        wire m_axil_cmac_arvalid,m_axil_cmac_rready,m_axil_cmac_arready,m_axil_cmac_rvalid;
        wire [31:0] m_axil_cmac_araddr,m_axil_cmac_rdata;
        // Both terms are registered on the board clock. Do the OR before
        // a further register so a transition cannot glitch either CDC input.
        reg host_guard=1;
        always @(posedge n6_opt_clk)
            host_guard<=n6_opt_rst || fabric_request || ((i==0) ? s3_guard : n6_test_active);
        d8_endpoint #(.PORT(i),.PCIE_Y(1-i),.BUILD_TIMESTAMP(BUILD_TIMESTAMP),
            .MIN_PKT_LEN(MIN_PKT_LEN),.MAX_PKT_LEN(MAX_PKT_LEN)) ep (
            .pcie_rxp(pcie_rxp[8*i+:8]),.pcie_rxn(pcie_rxn[8*i+:8]),
            .pcie_txp(pcie_txp[8*i+:8]),.pcie_txn(pcie_txn[8*i+:8]),
            .pcie_refclk_p(pcie_refclk_p[i]),.pcie_refclk_n(pcie_refclk_n[i]),.pcie_rstn(pcie_rstn_int[0]),
            .user_lnk_up(pcie_user_lnk_up[i]),.phy_ready(),.axis_aclk(axis_aclk[i]),.cmac_clk(cmac_clk[i]),.powerup_rstn(),
            .n6_host_enabled(n6_data_active[i]),.test_active(host_guard),.*);
        wire fabric_tx_valid,fabric_tx_last,fabric_tx_ready;
        wire fabric_rx_valid,fabric_rx_last,fabric_rx_err;
        wire [511:0] fabric_tx_data,fabric_rx_data;
        wire [63:0] fabric_tx_keep,fabric_rx_keep;
        d9_mac_io #(.PORT(i),.LOCAL_MAC(i==1)) streams(
            .mac_clk(cmac_clk[i]),.clk(fabric_clk),.run(run),.drop(drop[i]),
            .rx_valid(s_valid[i]),.rx_ready(s_ready[i]),.rx_last(s_last[i]),
            .rx_data(s_data[i]),.rx_size(s_size[i]),.rx_keep(s_keep[i]),
            .tx_valid(m_valid[i]),.tx_ready(m_ready[i]),.tx_last(m_last[i]),
            .tx_data(m_data[i]),.tx_size(m_size[i]),.tx_keep(m_keep[i]),.*);
        cmac_subsystem #(.CMAC_ID(i),.MIN_PKT_LEN(MIN_PKT_LEN),.MAX_PKT_LEN(MAX_PKT_LEN)) cmac_subsystem_inst (
    .fabric_request(fabric_request),.fabric_live(fabric_live[i]),
    .fabric_tx_valid(fabric_tx_valid),.fabric_tx_ready(fabric_tx_ready),
    .fabric_tx_data(fabric_tx_data),.fabric_tx_keep(fabric_tx_keep),.fabric_tx_last(fabric_tx_last),
    .fabric_rx_valid(fabric_rx_valid),.fabric_rx_last(fabric_rx_last),
    .fabric_rx_data(fabric_rx_data),.fabric_rx_keep(fabric_rx_keep),.fabric_rx_err(fabric_rx_err),
            .s3_measure(s3_measure),.s3_pulse((i==0) ? s3_pulse : 1'b0),
            .s3_valid(s3_valid[i]),.s3_data(s3_data[i]),.s3_rx(s3_rx[i]),
            .s3_tx(s3_tx[i]),.s3_lock(s3_lock[i]),
            .c4_mac_lease(c4_mac_lease),.c4_mac_sent(c4_mac_sent),
            .n6_arm_o(n6_arm[i]),.n6_tick_o(n6_tick[i]),.n6_alive_o(n6_alive[i]),.n6_link_o(n6_link[i]),
            .n6_host_enabled(n6_data_active[i]),.n6_host_link(pcie_user_lnk_up[i]),.n6_test_inhibit(n6_test_inhibit),
            .n6_temperature(n6_temperature),.n6_opt_clk(n6_opt_clk),.n6_opt_rst(n6_opt_rst),
            .s_axil_awvalid(m_axil_cmac_awvalid),.s_axil_awaddr(m_axil_cmac_awaddr),.s_axil_awready(m_axil_cmac_awready),
            .s_axil_wvalid(m_axil_cmac_wvalid),.s_axil_wdata(m_axil_cmac_wdata),.s_axil_wready(m_axil_cmac_wready),
            .s_axil_bvalid(m_axil_cmac_bvalid),.s_axil_bresp(m_axil_cmac_bresp),.s_axil_bready(m_axil_cmac_bready),
            .s_axil_arvalid(m_axil_cmac_arvalid),.s_axil_araddr(m_axil_cmac_araddr),.s_axil_arready(m_axil_cmac_arready),
            .s_axil_rvalid(m_axil_cmac_rvalid),.s_axil_rdata(m_axil_cmac_rdata),.s_axil_rresp(m_axil_cmac_rresp),.s_axil_rready(m_axil_cmac_rready),
            .s_axis_cmac_tx_tvalid(m_axis_cmac_tx_tvalid),.s_axis_cmac_tx_tready(m_axis_cmac_tx_tready),
            .s_axis_cmac_tx_tdata(m_axis_cmac_tx_tdata),.s_axis_cmac_tx_tkeep(m_axis_cmac_tx_tkeep),
            .s_axis_cmac_tx_tlast(m_axis_cmac_tx_tlast),.s_axis_cmac_tx_tuser_err(m_axis_cmac_tx_tuser_err),
            .m_axis_cmac_rx_tvalid(s_axis_cmac_rx_tvalid),.m_axis_cmac_rx_tdata(s_axis_cmac_rx_tdata),
            .m_axis_cmac_rx_tkeep(s_axis_cmac_rx_tkeep),.m_axis_cmac_rx_tlast(s_axis_cmac_rx_tlast),
            .m_axis_cmac_rx_tuser_err(s_axis_cmac_rx_tuser_err),
            .gt_rxp(qsfp_rxp[4*i+:4]),.gt_rxn(qsfp_rxn[4*i+:4]),.gt_txp(qsfp_txp[4*i+:4]),.gt_txn(qsfp_txn[4*i+:4]),
            .gt_refclk_p(qsfp_refclk_p[i]),.gt_refclk_n(qsfp_refclk_n[i]),
            .dual0_gt_ref_clk_p(dual0_gt_ref_clk_p),.dual0_gt_ref_clk_n(dual0_gt_ref_clk_n),
            .dual1_gt_ref_clk_p(dual1_gt_ref_clk_p),.dual1_gt_ref_clk_n(dual1_gt_ref_clk_n),
            .cmac_clk(cmac_clk[i]),.mod_rstn(cmac_mod_rstn),.mod_rst_done(cmac_rst_done),.axil_aclk(axil_aclk));
    end
endmodule
`default_nettype wire
