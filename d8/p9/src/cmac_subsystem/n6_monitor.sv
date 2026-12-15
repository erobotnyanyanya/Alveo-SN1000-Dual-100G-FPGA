// N6 CMAC diagnostic window. Only the shell reset clears the 32-bit counters.
`timescale 1ns/1ps
`default_nettype none
module n6_monitor #(
    parameter integer ID = 0,
    parameter integer INTERVAL = 16113281  // 50 ms at 322.265625 MHz
)(
    input wire mac_clk, mac_reset, aclk, aresetn,
    input wire aligned, rx_status, hi_ber, local_fault, remote_fault, rx_reset, tx_reset,
    input wire fec_enable, fec_aligned, hi_ser, tx_underflow, tx_overflow,
    input wire [3:0] am, input wire [7:0] lane_map, input wire [11:0] symbol_inc,
    input wire [2:0] bad_fcs,
    input wire fec_corrected, fec_uncorrected, rx_good, tx_packet, rx_packet, cw_inc,
    input wire awvalid, wvalid, bready, arvalid, rready,
    input wire [31:0] araddr,
    output wire awready, wready, arready, output wire [1:0] bresp,
    output reg bvalid, rvalid, output reg [1:0] rresp, output reg [31:0] rdata
);
    reg [31:0] corrected, uncorrected, fcs, good, tx, rx, cw;
    reg [31:0] symbols [0:3];
    reg underflow, overflow;
    wire [31:0] flags = {16'd0, am, overflow, underflow, hi_ser, fec_aligned, fec_enable,
                         tx_reset, rx_reset, remote_fault, local_fault, hi_ber, rx_status, aligned};
    always @(posedge mac_clk) begin
        if (mac_reset) begin
            corrected<=0; uncorrected<=0; fcs<=0; good<=0; tx<=0; rx<=0; cw<=0;
            overflow<=0; underflow<=0;
        end else begin
            if (!rx_reset) begin
                corrected<=corrected+fec_corrected;
                uncorrected<=uncorrected+fec_uncorrected;
                fcs<=fcs+bad_fcs; good<=good+rx_good;
                rx<=rx+rx_packet; cw<=cw+cw_inc;
            end
            if (!tx_reset) begin
                underflow<=underflow|tx_underflow; overflow<=overflow|tx_overflow;
                tx<=tx+tx_packet;
            end
        end
    end
    for (genvar i=0; i<4; i=i+1) begin : count
        always @(posedge mac_clk) begin
            if (mac_reset) symbols[i]<=0;
            else if (!rx_reset) symbols[i]<=symbols[i]+symbol_inc[3*i+:3];
        end
    end

    // Hold all words stable from one source cycle before SEND through RCV.
    // Complete any pending handshake even during a port reset.
    localparam W=13*32;
    reg [W-1:0] payload = 0, snapshot;
    reg [$clog2(INTERVAL+1)-1:0] timer = 0;
    reg send = 0, staged = 0;
    wire ack, arrived;
    wire [W-1:0] received;
    always @(posedge mac_clk) begin
        if (send && ack) send<=0;
        if (mac_reset) begin timer<=0; staged<=0; end
        else if (staged) begin send<=1; staged<=0; end
        else if (timer != 0) timer<=timer-1'b1;
        else if (!send && !ack) begin
            payload<={cw,rx,tx,symbols[3],symbols[2],symbols[1],symbols[0],
                      good,fcs,uncorrected,corrected,24'd0,lane_map,flags};
            staged<=1;
            timer<=INTERVAL-2;
        end
    end
    xpm_cdc_handshake #(.DEST_EXT_HSK(0), .SRC_SYNC_FF(3), .DEST_SYNC_FF(3),
                        .INIT_SYNC_FF(1), .WIDTH(W)) transfer (
        .src_clk(mac_clk), .src_in(payload), .src_send(send), .src_rcv(ack),
        .dest_clk(aclk), .dest_out(received), .dest_req(arrived), .dest_ack(1'b0));

    reg [31:0] version;
    always @(posedge aclk) begin
        if (!aresetn) begin version<=0; snapshot<=0; end
        else if (arrived) begin
            snapshot<=received;
            version<=(&version) ? 1 : version+1'b1;
        end
    end
    // Serve AXI-Lite even if the MAC clock stops. No live CDC on a read.
    // AXI-Lite address and write data can arrive in either order.
    reg aw_pending, w_pending;
    assign arready = aresetn && !rvalid;
    assign awready = aresetn && !bvalid && !aw_pending;
    assign wready  = aresetn && !bvalid && !w_pending;
    assign bresp = 2'b10;
    wire [511:0] words = {32'b0, snapshot, version, (32'h4e364300 | ID)};
    always @(posedge aclk) begin
        if (!aresetn) begin
            aw_pending<=0; w_pending<=0; bvalid<=0;
            rvalid<=0; rdata<=0; rresp<=0;
        end else begin
            if (rvalid && rready) rvalid<=0;
            if (arvalid && arready) begin
                rvalid<=1;
                if (araddr[31:6]!=0 || araddr[1:0]!=0) begin
                    rresp<=2'b10; rdata<=0;
                end else begin
                    rresp<=0; rdata<=words[32*araddr[5:2]+:32];
                end
            end
            if (awvalid && awready) aw_pending<=1;
            if (wvalid && wready) w_pending<=1;
            if (aw_pending && w_pending) begin
                aw_pending<=0; w_pending<=0; bvalid<=1;
            end
            if (bvalid && bready) bvalid<=0;
        end
    end
endmodule
`default_nettype wire
