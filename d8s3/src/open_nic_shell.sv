// U45N D8, two independent host endpoints plus the original Arm port.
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
    d8_arm arm_inst (
        .rxp(pcie_rxp[23:16]),.rxn(pcie_rxn[23:16]),
        .txp(pcie_txp[23:16]),.txn(pcie_txn[23:16]),
        .refp(pcie_refclk_p[2]),.refn(pcie_refclk_n[2]),.perst_n(pcie_rstn_int[1]));
    n6_board board_inst (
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
    (* KEEP = "TRUE" *) wire [1:0] axis_aclk, cmac_clk;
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
        d8_endpoint #(.PORT(i),.PCIE_Y(1-i),.BUILD_TIMESTAMP(BUILD_TIMESTAMP),
            .MIN_PKT_LEN(MIN_PKT_LEN),.MAX_PKT_LEN(MAX_PKT_LEN)) ep (
            .pcie_rxp(pcie_rxp[8*i+:8]),.pcie_rxn(pcie_rxn[8*i+:8]),
            .pcie_txp(pcie_txp[8*i+:8]),.pcie_txn(pcie_txn[8*i+:8]),
            .pcie_refclk_p(pcie_refclk_p[i]),.pcie_refclk_n(pcie_refclk_n[i]),.pcie_rstn(pcie_rstn_int[0]),
            .user_lnk_up(pcie_user_lnk_up[i]),.phy_ready(),.axis_aclk(axis_aclk[i]),.cmac_clk(cmac_clk[i]),.powerup_rstn(),
            .n6_host_enabled(n6_data_active[i]),.test_active((i==0) ? s3_guard : n6_test_active),.*);
        cmac_subsystem #(.CMAC_ID(i),.MIN_PKT_LEN(MIN_PKT_LEN),.MAX_PKT_LEN(MAX_PKT_LEN)) cmac_subsystem_inst (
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
