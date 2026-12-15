// SPDX-License-Identifier: CERN-OHL-S-2.0
`timescale 1ns/1ps
`default_nettype none
// Two identical engines, one in each native CMAC clock domain.
// cmd[1] arms both the checker and the one-shot. cmd[0] requests TX.
// cmd[2] selects a short commissioning run, never an internal loopback.
module sn1000_optical_test #(
    parameter bit PORT = 0,
    parameter logic [32:0] FRAME_COUNT = 33'd5500000000
)(
    input wire clk, rst, link_ready, tx_fault,
    input wire start_tx, arm_rx, local_test,
    taxi_axis_if.snk rx,
    taxi_axis_if.src tx,
    output reg [32:0] sent = 0, good = 0, bad = 0,
    output wire [47:0] tx_cycles,
    output reg tx_link_lost = 0, rx_link_lost = 0
);
    // 128 full transfers = 8192 bytes. CMAC appends and checks the FCS.
    // Use a changing, deterministic pattern and a distinct source per direction.
    function automatic logic [511:0] payload(input bit source_port,
            input logic [32:0] seq, input logic [6:0] beat);
        logic [31:0] x;
        x = seq[31:0] ^ {source_port,beat,beat,source_port,~beat,source_port,~beat,~source_port};
        for (int i=0; i<16; i++)
            payload[i*32+:32] = ((x<<i) | (x>>(32-i))) ^ (32'h9e3779b9 * (i+1));
        if (beat == 0) payload[160:0] = {seq, 7'd0, source_port, 8'h06, 16'hb588,
            source_port ? 48'h020000000002 : 48'h010000000002,
            source_port ? 48'h010000000002 : 48'h020000000002};
    endfunction

    reg [6:0] index_tx=0;
    reg busy=0, launched=0, stopping=0;
    reg [32:0] last_seq=0;
    reg [23:0] cycles_lo=0, cycles_hi=0;
    assign tx_cycles={cycles_hi,cycles_lo};
    assign tx.tvalid=busy;
    assign tx.tdata=payload(PORT,sent,index_tx);
    assign tx.tkeep='1;
    assign tx.tlast=&index_tx;
    assign tx.tuser='0;
    assign rx.tready=1'b1;

    always @(posedge clk) begin
        if (rst || (!arm_rx && !busy)) begin
            index_tx<=0; busy<=0; launched<=0; stopping<=0;
            sent<=0; cycles_lo<=0; cycles_hi<=0; tx_link_lost<=0;
        end else if (!link_ready || tx_fault) begin
            busy<=0; tx_link_lost<=1;
        end else if (busy) begin
            cycles_lo<=cycles_lo+1'b1;
            if (&cycles_lo) cycles_hi<=cycles_hi+1'b1;
            if (!start_tx || !arm_rx) stopping<=1;
            if (tx.tready) begin
                index_tx<=index_tx+1'b1;
                if (&index_tx) begin
                    sent<=sent+1'b1;
                    if (sent==last_seq || stopping || !start_tx || !arm_rx) busy<=0;
                end
            end
        end else if (arm_rx && start_tx && !launched && !tx_link_lost) begin
            last_seq<=local_test ? 33'd16383 : FRAME_COUNT-1'b1;
            busy<=1; launched<=1;
        end
    end

    // Compare every byte. Pipeline wide comparisons before updating frame counts.
    reg [6:0] index_rx=0;
    reg [32:0] received=0;
    reg [511:0] actual, expected;
    reg [15:0] unequal;
    reg invalid=0, invalid_q=0, in_frame_error=0;
    reg v0=0, v1=0, end0=0, end1=0;
    wire error_now=invalid_q || (|unequal);
    always @(posedge clk) begin
        actual<=rx.tdata;
        expected<=payload(!PORT,received,index_rx);
        invalid<=rx.tkeep!='1 || rx.tuser!='0 || rx.tlast!=(&index_rx);
        invalid_q<=invalid;
        for(int i=0;i<16;i++) unequal[i]<=actual[32*i+:32]!=expected[32*i+:32];
        end0<=rx.tlast; end1<=end0;
        if (rst || !arm_rx) begin
            v0<=0; v1<=0; index_rx<=0; received<=0;
            good<=0; bad<=0; in_frame_error<=0; rx_link_lost<=0;
        end else if (!link_ready) begin
            rx_link_lost<=1;
        end else if (!rx_link_lost) begin
            v0<=rx.tvalid; v1<=v0;
            if (rx.tvalid) begin
                index_rx<=rx.tlast ? 7'd0 : index_rx+1'b1;
                if (rx.tlast) received<=received+1'b1;
            end
            if (v1) begin
                if (end1) begin
                    if (in_frame_error || error_now) bad<=bad+1'b1;
                    else good<=good+1'b1;
                    in_frame_error<=0;
                end else if (error_now) in_frame_error<=1;
            end
        end
    end
endmodule
`resetall
