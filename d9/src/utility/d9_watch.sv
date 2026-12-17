// The management clock keeps running when an Arm function is in reset.
// Require several genuine edges before offering either optical port to Arm.
// One or more missing heartbeat periods revoke the lease. The gate latches
// the fault and requires an explicit OFF even after the Arm recovers.
`timescale 1ns/1ps
`default_nettype none
module d9_watch(
    input wire board_clk,board_reset,arm_clk,arm_resetn,arm_ok,
    output wire arm_ready,heartbeat
);
    reg [5:0] divider=0;
    always @(posedge arm_clk) begin
        if(!arm_resetn) divider<=0;
        else divider<=divider+1'b1;
    end
    wire tick,allowed,reset_ok,stretched;
    xpm_cdc_array_single #(.WIDTH(2),.SRC_INPUT_REG(1),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
        observe(.src_clk(arm_clk),.src_in({divider[5],arm_ok}),
                .dest_clk(board_clk),.dest_out({tick,allowed}));
    // Capture a reset pulse even if the Arm clock has already stopped.
    xpm_cdc_async_rst #(.DEST_SYNC_FF(5),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
        rst(.src_arst(arm_resetn),.dest_clk(board_clk),.dest_arst(stretched));
    xpm_cdc_single #(.SRC_INPUT_REG(0),.DEST_SYNC_FF(3),.INIT_SYNC_FF(1))
        sample_reset(.src_clk(1'b0),.src_in(stretched),.dest_clk(board_clk),.dest_out(reset_ok));
    reg [7:0] silent=0;
    reg [2:0] edges=0;
    reg last=0;
    always @(posedge board_clk) begin
        last<=tick;
        if(board_reset || !reset_ok || !allowed) begin
            silent<=0; edges<=0;
        end else if(tick!=last) begin
            silent<=0;
            if(!(&edges)) edges<=edges+1'b1;
        end else if(&silent) edges<=0;
        else silent<=silent+1'b1;
    end
    assign heartbeat=&edges;
    assign arm_ready=heartbeat && reset_ok && allowed && !board_reset;
endmodule
`default_nettype wire
