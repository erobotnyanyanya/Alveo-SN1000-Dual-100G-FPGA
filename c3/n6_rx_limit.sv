`timescale 1ns/1ps
// N6 first-stage single-buffer envelope, after the PHY strips the FCS.
// The CMAC supplies full 64-byte beats and contiguous LSB-first final TKEEP.
module n6_rx_limit (
    input wire clk, rstn, valid, last, input wire [63:0] keep, output wire reject
);
    reg [4:0] beats;
    always @(posedge clk) begin
        if (!rstn || (valid && last)) beats<=0;
        else if (valid && beats<24) beats<=beats+1'b1;
    end
    assign reject = valid && (
        // A legal minimum 64-byte Ethernet frame loses its 4 FCS bytes here.
        (!last && !(&keep)) || (last && (!keep[0] || (beats==0 && !(&keep[59:0])))) ||
        beats>=24 || (beats==23 && (!last || (|keep[63:46]))));
endmodule
