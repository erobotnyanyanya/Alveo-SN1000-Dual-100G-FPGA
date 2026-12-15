// Every signal is in this port's CMAC rx_clk domain. No control outputs.
`timescale 1ns/1ps
`default_nettype none
module fec_observer (
    input wire clk, rst,
    input wire [11:0] inc,
    input wire cw,
    input wire [7:0] mapping,
    input wire [3:0] am,
    input wire aligned, hi_ser,
    output wire [191:0] data
);
    reg [11:0] err_q;
    reg cw_q;
    reg [7:0] map_q, first_map, delay_lock;
    reg [3:0] am_q, lost;
    reg align_q, hi_q, valid, changed, had_hi, had_unlock;
    reg [31:0] total;
    reg [31:0] error_count[0:3];
    always @(posedge clk) begin
        if (rst) begin
            err_q<=0; cw_q<=0; total<=0;
            map_q<=0; am_q<=0; align_q<=0; hi_q<=0;
            delay_lock<=0; first_map<=0; valid<=0; changed<=0;
            lost<=0; had_hi<=0; had_unlock<=0;
        end else begin
            err_q<=inc; cw_q<=cw;
            total<=total+{31'd0,cw_q};
            map_q<=mapping; am_q<=am; align_q<=aligned; hi_q<=hi_ser;
            if (!valid) begin
                if (!align_q || !(&am_q)) delay_lock<=0;
                else if (&delay_lock) begin first_map<=map_q; valid<=1; end
                else delay_lock<=delay_lock+1'b1;
            end else begin
                if (align_q && (&am_q) && map_q!=first_map) changed<=1;
                lost<=lost | (~am_q);
                had_hi<=had_hi | hi_q;
                had_unlock<=had_unlock | !align_q;
            end
        end
    end
    for (genvar n=0; n<4; n=n+1) begin : accumulate
        always @(posedge clk) begin
            if (rst) error_count[n]<=0;
            else error_count[n]<=error_count[n]+{29'd0,err_q[3*n+:3]};
        end
        assign data[32*n+:32]=error_count[n];
    end
    assign data[191:128]={8'hF5,had_hi,had_unlock,lost,changed,valid,first_map,map_q,total};
endmodule
`default_nettype wire
