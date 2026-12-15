// SPDX-License-Identifier: CERN-OHL-S-2.0
`timescale 1ns/1ps
module tb_optical_test;
    reg clk = 0;
    always #2 clk = !clk;
    reg [1:0] start_tx = 0, arm_rx = 0;
    reg link_ready = 1;
    reg corrupt = 0;
    wire [1:0] tx_lost, rx_lost;
    wire [31:0] sent[2], good[2], bad[2];
    taxi_axis_if #(.DATA_W(512), .USER_EN(1)) rx[2](), tx[2]();

    for (genvar p = 0; p < 2; p++) begin : ports
        localparam integer peer = 1 - p;
        assign rx[p].tvalid = tx[peer].tvalid;
        assign rx[p].tdata = tx[peer].tdata ^ (corrupt && sent[peer] == 17 ? 512'h1 : 512'h0);
        assign rx[p].tkeep = tx[peer].tkeep;
        assign rx[p].tlast = tx[peer].tlast;
        assign rx[p].tuser = tx[peer].tuser;
        assign tx[peer].tready = rx[p].tready;
        sn1000_optical_test #(.PORT(p != 0)) dut (
            .clk(clk), .link_ready(link_ready), .start_tx(start_tx[p]), .arm_rx(arm_rx[p]),
            .rx(rx[p]), .tx(tx[p]), .sent(sent[p]), .good(good[p]), .bad(bad[p]),
            .tx_link_lost(tx_lost[p]), .rx_link_lost(rx_lost[p])
        );
    end

    task automatic run_direction(input integer source_port, input bit inject_error);
        integer sink;
        sink = 1 - source_port;
        @(negedge clk);
        corrupt = inject_error;
        arm_rx[sink] = 1;
        @(negedge clk);
        start_tx[source_port] = 1;
        repeat (8400) @(negedge clk);
        if (sent[source_port] !== 256 || good[sink] !== 256-int'(inject_error) ||
            bad[sink] !== int'(inject_error) || sent[sink] !== 0 || {tx_lost,rx_lost} !== 0)
            $fatal(1, "Direction %d failed: sent=%d good=%d bad=%d", source_port,
                sent[source_port], good[sink], bad[sink]);
        start_tx = 0;
        arm_rx = 0;
        repeat (2) @(negedge clk);
    endtask

    initial begin
        run_direction(0, 0);
        run_direction(1, 0);
        run_direction(0, 1);
        arm_rx = 2'b10;
        start_tx = 2'b01;
        repeat (100) @(negedge clk);
        link_ready = 0;
        repeat (2) @(negedge clk);
        link_ready = 1;
        repeat (8400) @(negedge clk);
        if (sent[0] !== 4 || tx_lost !== 2'b01 || rx_lost !== 2'b10)
            $fatal(1, "A dropped link did not stop the burst");
        $display("OPTICAL_TEST_SIM_PASSED");
        $finish;
    end
endmodule
