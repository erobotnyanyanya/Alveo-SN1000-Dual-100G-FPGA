// Policy is in the board clock domain. 0x00c is the existing VIO default.
// An armed mode is immutable. Always go back through OFF after loss of
// ownership or a link. Never infer permission for Arm DMA from link-up.
`timescale 1ns/1ps
`default_nettype none
module d9_gate #(
    // 125 MHz board clock: 34 s to start, then at most 8.59 s of optical test.
    parameter int unsigned REQUEST_CYCLES = 32'd4_250_000_000,
    parameter int unsigned OPTICAL_CYCLES = 32'd1_073_741_824
) (
    input wire clk,rst,clocks_ok,input wire [9:0] command,
    input wire qualified, input wire [1:0] live, input wire arm_enabled,arm_ready,
    output reg request=0,output reg grant=0,output reg start=0,
    output reg [1:0] mode=0,output reg tripped=0
);
    wire off=command==10'h00c;
    wire [1:0] wanted=command==10'h2d1 ? 2'd1 : command==10'h2d2 ? 2'd2 :
                      command==10'h2d3 ? 2'd3 : 2'd0;
    reg [9:0] age=0;
    reg ready=0;
    // Neither a bouncing live input nor a short Arm enable can renew a lease.
    // Expiry wins even if the startup guard would finish on the same edge.
    localparam int WAIT_W=REQUEST_CYCLES<=1 ? 1 : $clog2(REQUEST_CYCLES);
    localparam int TEST_W=OPTICAL_CYCLES<=1 ? 1 : $clog2(OPTICAL_CYCLES);
    reg [WAIT_W-1:0] waiting=0;
    reg [TEST_W-1:0] running=0;
    wire pending=request && !start;
    wire optical=start && mode!=3;
    wire expired=(pending && waiting==REQUEST_CYCLES-1) ||
                 (optical && running==OPTICAL_CYCLES-1);
    always @(posedge clk) begin
        if(rst || !pending) waiting<=0;
        else waiting<=waiting+1'b1;
        if(rst || !optical) running<=0;
        else running<=running+1'b1;
    end
    always @(posedge clk) begin
        if(rst) begin
            age<=0; ready<=0; request<=0; grant<=0; start<=0; mode<=0; tripped<=0;
        end else if(!clocks_ok) begin
            // Do not count time spent in OFF while either MAC is frozen.
            age<=0; ready<=0; request<=0; grant<=0; start<=0; mode<=0; tripped<=1;
        end else if(off) begin
            request<=0; grant<=0; start<=0; mode<=0;
            if(request || mode!=0) begin age<=0; ready<=0; end
            else if(!ready) begin
                if(&age) begin ready<=1; tripped<=0; age<=0; end
                else age<=age+1'b1;
            end
        end else if(!ready || !qualified || !wanted || (mode!=0 && wanted!=mode) ||
                    (wanted==3 && !arm_ready) || expired ||
                    (start && (live!=3 || (mode==3 && !arm_enabled))) || (grant && live!=3)) begin
            age<=0; ready<=0; request<=0; start<=0; grant<=0; tripped<=1;
        end else if(!request) begin
            mode<=wanted;
            if(&age) begin request<=1; age<=0; end
            else age<=age+1'b1;
        end else if(live==3) begin
            if(mode==3) grant<=1;
            if(mode!=3 || arm_enabled) begin
                if(&age) start<=1;
                else age<=age+1'b1;
            end else age<=0;
        end else age<=0;
    end
endmodule
`default_nettype wire

`timescale 1ns/1ps
`default_nettype none
// ticks are the already synchronized mac_clk/128 heartbeats from n6_board.
// Both must be present even when the switch clock itself has stopped.
module d9_clock_guard(
    input wire board_clk,board_reset,
    input wire [1:0] ticks,
    input wire fabric_clk,start,
    input wire [1:0] mode,
    output wire clocks_ok,permit,armed_n,
    output reg run=0,
    output reg [1:0] mode_q=0
);
    wire [1:0] alive;
    for(genvar i=0; i<2; i++) begin : pulse
        reg [6:0] quiet=0;
        reg [2:0] edges=0;
        reg last=0;
        always @(posedge board_clk) begin
            last<=ticks[i];
            if(board_reset) begin
                edges<=0; quiet<=0;
            end else if(ticks[i]!=last) begin
                quiet<=0;
                if(!(&edges)) edges<=edges+1'b1;
            end else if(&quiet) edges<=0;
            else quiet<=quiet+1'b1;
        end
        assign alive[i]=&edges;
    end
    assign clocks_ok=&alive;
    // The gate holds mode constant >1024 board cycles before start.
    // Revocation must reach run, mode and the Arm lease with no MAC edges.
    wire [1:0] mode_sync;
    xpm_cdc_array_single #(.WIDTH(2),.SRC_INPUT_REG(1),.DEST_SYNC_FF(3),.INIT_SYNC_FF(1))
        route_bridge(.src_clk(board_clk),.src_in(mode),.dest_clk(fabric_clk),.dest_out(mode_sync));
    xpm_cdc_async_rst #(.DEST_SYNC_FF(8),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
        permit_bridge(.src_arst(start),.dest_clk(fabric_clk),.dest_arst(armed_n));
    reg [3:0] enter=0;
    assign permit=enter[3];
    always @(posedge fabric_clk or negedge armed_n) begin
        if(!armed_n) begin
            enter<=0;
            mode_q<=0;
            run<=0;
        end else begin
            enter<={enter[2:0],1'b1};
            if(!run && permit) mode_q<=mode_sync;
            run<=permit;
        end
    end
endmodule
`default_nettype wire
