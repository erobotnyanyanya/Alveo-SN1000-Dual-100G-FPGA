// No QDMA owns the CMS, configuration flash or SysMon bus. The U45N
// satellite interface has its own clock and no host-controlled reset path.
`timescale 1ns/1ps
`default_nettype none
module d8_management(
    input wire clk125,rst125,
    output wire [9:0] temperature,
    input wire [1:0] satellite_gpio,
    input wire rxd,output wire txd
);
    system_management_wiz system_management_wiz_inst (
        .vp(1'b0),.vn(1'b0),.temp_out(temperature),
        .s_axi_aclk(clk125),.s_axi_aresetn(!rst125),
        .s_axi_awaddr('0),.s_axi_awvalid(1'b0),.s_axi_wdata(32'd0),
        .s_axi_wstrb(4'h0),.s_axi_wvalid(1'b0),.s_axi_bready(1'b1),
        .s_axi_araddr('0),.s_axi_arvalid(1'b0),.s_axi_rready(1'b1));
    wire clk50_raw,clk50,locked,resetn;
    clk_wiz_50Mhz clk_wiz_cms_inst (
        .clk_in1(clk125),.resetn(!rst125),.clk_out1(clk50_raw),.locked(locked));
    BUFG clk_50mhz_bufg_inst (.I(clk50_raw),.O(clk50));
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),.RST_ACTIVE_HIGH(0))
        cms_reset (.src_arst(locked),.dest_clk(clk50),.dest_arst(resetn));
    cms_subsystem_wrapper cms_subsystem_wrapper_inst (
        .aclk_ctrl_0(clk50),.aresetn_ctrl_0(resetn),
        .s_axi_ctrl_0_araddr(18'd0),.s_axi_ctrl_0_arprot(3'd0),.s_axi_ctrl_0_arvalid(1'b0),
        .s_axi_ctrl_0_awaddr(18'd0),.s_axi_ctrl_0_awprot(3'd0),.s_axi_ctrl_0_awvalid(1'b0),
        .s_axi_ctrl_0_bready(1'b1),.s_axi_ctrl_0_rready(1'b1),
        .s_axi_ctrl_0_wdata(32'd0),.s_axi_ctrl_0_wstrb(4'd0),.s_axi_ctrl_0_wvalid(1'b0),
        .satellite_gpio_0(satellite_gpio),.satellite_uart_0_rxd(rxd),.satellite_uart_0_txd(txd));
endmodule
`default_nettype wire
