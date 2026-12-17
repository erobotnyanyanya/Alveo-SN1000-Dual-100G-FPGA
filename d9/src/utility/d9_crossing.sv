// Direction-specific clock bridge, preserving byte enables and length.
`timescale 1ns/1ps
`default_nettype none
module d9_crossing(
    input wire lease,src,dst, input wire sv,sl,output wire sr,
    input wire [511:0] sd,input wire [63:0] sk,input wire [15:0] sn,
    output wire mv,ml,input wire mr,
    output wire [511:0] md,output wire [63:0] mk,output wire [15:0] mn
);
    // Catch a revoked lease even when one of the clocks is stopped.
    // Stretch each reset locally. Only the fully synchronous second
    // stage drives the FIFO and the corresponding AXIS handshakes.
    wire src_release,dst_release,src_up,dst_up,ready,valid;
    xpm_cdc_async_rst #(.DEST_SYNC_FF(10),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
      source_reset (.src_arst(lease),.dest_clk(src),.dest_arst(src_release));
    xpm_cdc_async_rst #(.DEST_SYNC_FF(10),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
      sink_reset (.src_arst(lease),.dest_clk(dst),.dest_arst(dst_release));
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
      source_permit(.src_clk(1'b0),.src_in(src_release),.dest_clk(src),.dest_out(src_up));
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
      sink_permit(.src_clk(1'b0),.src_in(dst_release),.dest_clk(dst),.dest_out(dst_up));
    assign sr=src_up && ready;
    assign mv=dst_up && valid;
    xpm_fifo_axis #(.CLOCKING_MODE("independent_clock"),.FIFO_MEMORY_TYPE("block"),
        .FIFO_DEPTH(256),.CDC_SYNC_STAGES(4),.TDATA_WIDTH(512),.TUSER_WIDTH(16),
        .TDEST_WIDTH(1),.TID_WIDTH(1),.PACKET_FIFO("false"),.USE_ADV_FEATURES("1000"))
      fifo(.s_aclk(src),.s_aresetn(src_up),.m_aclk(dst),
        .s_axis_tvalid(sv && src_up),.s_axis_tready(ready),.s_axis_tlast(sl),
        .s_axis_tdata(sd),.s_axis_tkeep(sk),.s_axis_tstrb(sk),.s_axis_tuser(sn),
        .s_axis_tid(1'b0),.s_axis_tdest(1'b0),.injectsbiterr_axis(1'b0),.injectdbiterr_axis(1'b0),
        .m_axis_tvalid(valid),.m_axis_tready(mr && dst_up),.m_axis_tlast(ml),
        .m_axis_tdata(md),.m_axis_tkeep(mk),.m_axis_tuser(mn));
endmodule
`default_nettype wire
