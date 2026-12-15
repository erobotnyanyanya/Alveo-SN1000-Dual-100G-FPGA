// SPDX-License-Identifier: CERN-OHL-S-2.0
`timescale 1ns/1ps
`default_nettype none
module sn1000_optical_test #(
    parameter bit PORT = 0
)(
    input wire clk,
    input wire link_ready,
    input wire start_tx, arm_rx,
    taxi_axis_if.snk rx,
    taxi_axis_if.src tx,
    output reg [31:0] sent = 0, good = 0, bad = 0,
    output reg tx_link_lost = 0, rx_link_lost = 0
);
    localparam logic [31:0] FRAME_COUNT = 256;
    reg [31:0] received = 0;
    reg [4:0] gap = 0;
    reg continuation = 0;

    function automatic logic [511:0] frame(input bit source_port, input logic [31:0] sequence_number);
        // 64 bytes before FCS. AXI byte 0 is the low byte of the vector.
        frame = {{11{32'h5a93c76e}}, sequence_number, 8'(source_port),
            8'h01, 16'hb588, 48'h010000000002, 48'h020000000002};
    endfunction

    assign tx.tvalid = start_tx && link_ready && !tx_link_lost &&
        sent < FRAME_COUNT && gap == 0;
    assign tx.tdata = frame(PORT, sent);
    assign tx.tkeep = '1;
    assign tx.tlast = 1'b1;
    assign tx.tuser = '0;
    assign rx.tready = 1'b1;

    always @(posedge clk) begin
        if (!start_tx) begin
            sent <= 0;
            gap <= 0;
            tx_link_lost <= 0;
        end else if (!link_ready) begin
            tx_link_lost <= 1;
        end else if (tx.tvalid && tx.tready) begin
            sent <= sent + 1;
            gap <= '1;
        end else if (gap != 0) begin
            gap <= gap - 1;
        end

        if (!arm_rx) begin
            received <= 0;
            good <= 0;
            bad <= 0;
            continuation <= 0;
            rx_link_lost <= 0;
        end else if (!link_ready) begin
            rx_link_lost <= 1;
        end else if (rx.tvalid && !rx_link_lost) begin
            continuation <= !rx.tlast;
            if (rx.tlast) begin
                received <= received + 1;
                if (!continuation && rx.tkeep == '1 && rx.tuser == '0 &&
                        received < FRAME_COUNT && rx.tdata == frame(!PORT, received))
                    good <= good + 1;
                else
                    bad <= bad + 1;
            end
        end
    end
endmodule
`resetall
