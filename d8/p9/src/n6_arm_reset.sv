// Transfer one-cycle shell reset requests to the second QDMA clock.
// All state powers up idle. A shared reset is an incoming request, not
// an asynchronous clear of an in-flight transfer. Never bypass a stopped clock.
`timescale 1ns/1ps
`default_nettype none
module n6_arm_reset(
    input  wire host_clk, arm_clk, host_rstn, arm_done,
    output reg  arm_rstn = 1'b1,
    output reg  host_done = 1'b0
);
    reg req=0, ack=0, pending=0;
    wire remote_req, returned_ack;
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1)) request_sync (
        .src_clk(host_clk), .src_in(req), .dest_clk(arm_clk), .dest_out(remote_req));
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1)) ack_sync (
        .src_clk(arm_clk), .src_in(ack), .dest_clk(host_clk), .dest_out(returned_ack));

    // Four-phase, return-to-zero handshake. A new reset while busy
    // is coalesced into a follow-up request, never an early completion.
    reg returning=0;
    always @(posedge host_clk) begin
        if (!host_rstn) begin
            host_done <= 0;
            pending <= 1;
        end
        if (req) begin
            if (returned_ack) begin
                req <= 0;
                returning <= 1;
            end
        end else if (!returned_ack) begin
            returning <= 0;
            if (pending || !host_rstn) begin
                req <= 1;
                pending <= 0;
                host_done <= 0;
            end else if (returning) host_done <= 1;
        end
    end

    localparam [1:0] IDLE=0, WAIT_LOW=1, WAIT_HIGH=2, FLUSH=3;
    reg [1:0] state=IDLE;
    reg [3:0] guard=0;
    always @(posedge arm_clk) begin
        arm_rstn <= 1;
        case (state)
            IDLE: if (remote_req) begin
                arm_rstn <= 0;
                state <= WAIT_LOW;
            end
            // generic_reset can still show its previous done level for
            // several clocks after our pulse. Require a fresh low then high.
            WAIT_LOW: if (!arm_done) state <= WAIT_HIGH;
            WAIT_HIGH: if (arm_done) begin
                guard <= 0;
                state <= FLUSH;
            end
            FLUSH: begin
                // generic_reset stays in S_FLUSH for nine local clocks.
                if (guard < 10) guard <= guard + 1'b1;
                else if (!ack) ack <= 1;
                else if (!remote_req) begin
                    ack <= 0;
                    state <= IDLE;
                end
            end
        endcase
    end
endmodule
`default_nettype wire
