// SPDX-License-Identifier: CERN-OHL-S-2.0
// SN1000 first-bring-up path: complete-frame validation and clock crossing.
// Deliberately store-and-forward; this is NOT the final cut-through implementation.
`timescale 1ns/1ps
`default_nettype none
module sn1000_forward_path #(
    parameter bit LOCAL_LOOPBACK = 0,
    parameter int FIFO_BYTES = 32768
)(
    input wire [1:0] rx_clk, rx_rst, tx_clk, tx_rst,
    taxi_axis_if.snk rx[2],
    taxi_axis_if.src tx[2],
    output logic [31:0] accepted_frames[2],
    output logic [31:0] bad_frames[2],
    output logic [31:0] overflow_frames[2],
    output logic [31:0] transmitted_frames[2],
    output wire [1:0] underflow
);
    for (genvar p=0; p<2; p++) begin: port_path
        localparam int D = LOCAL_LOOPBACK ? p : 1-p;
        taxi_axis_if #(.DATA_W(512), .USER_EN(1), .USER_W(1)) buffered();
        wire good, bad, overflow;
        taxi_axis_async_fifo #(
            .DEPTH(FIFO_BYTES), .RAM_PIPELINE(2),
            .FRAME_FIFO(1), .DROP_OVERSIZE_FRAME(1),
            .DROP_BAD_FRAME(1), .DROP_WHEN_FULL(1)
        ) frame_fifo (
            .s_clk(rx_clk[p]), .s_rst(rx_rst[p]), .s_axis(rx[p]),
            .m_clk(tx_clk[D]), .m_rst(tx_rst[D]), .m_axis(buffered),
            .s_pause_req(1'b0), .m_pause_req(1'b0),
            .s_status_good_frame(good), .s_status_bad_frame(bad),
            .s_status_overflow(overflow)
        );
        // CMAC strips RX FCS and inserts TX FCS. Pad to 60 bytes before TX FCS.
        taxi_axis_pad #(.MIN_LEN_W(8), .UNDERFLOW_DROP_EN(1)) tx_pad (
            .clk(tx_clk[D]), .rst(tx_rst[D]),
            .s_axis(buffered), .m_axis(tx[D]),
            .cfg_pad_en(1'b1), .cfg_min_pkt_len(8'd59),
            .stat_err_underflow(underflow[D])
        );
        always_ff @(posedge rx_clk[p]) begin
            if (rx_rst[p]) begin
                accepted_frames[p] <= 0;
                bad_frames[p] <= 0;
                overflow_frames[p] <= 0;
            end else begin
                accepted_frames[p] <= accepted_frames[p] + 32'(good);
                bad_frames[p] <= bad_frames[p] + 32'(bad);
                overflow_frames[p] <= overflow_frames[p] + 32'(overflow);
            end
        end
        always_ff @(posedge tx_clk[D]) begin
            if (tx_rst[D]) transmitted_frames[D] <= 0;
            else if (tx[D].tvalid && tx[D].tready && tx[D].tlast)
                transmitted_frames[D] <= transmitted_frames[D] + 1;
        end
    end
endmodule
`resetall
