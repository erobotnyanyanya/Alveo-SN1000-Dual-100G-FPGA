// No QDMA owns the CMS, configuration flash or SysMon bus. The U45N
// satellite interface has its own clock and no host-controlled reset path.
`timescale 1ns/1ps
`default_nettype none
module d8_management(
    input wire clk125,rst125,
    output wire [9:0] temperature,
    input wire [1:0] satellite_gpio,
    input wire rxd,output wire txd,output wire s3_ready
);
    system_management_wiz system_management_wiz_inst (
        .vp(1'b0),.vn(1'b0),.temp_out(temperature),
        .s_axi_aclk(clk125),.s_axi_aresetn(!rst125),
        .s_axi_awaddr('0),.s_axi_awvalid(1'b0),.s_axi_wdata(32'd0),
        .s_axi_wstrb(4'h0),.s_axi_wvalid(1'b0),.s_axi_bready(1'b1),
        .s_axi_araddr('0),.s_axi_arvalid(1'b0),.s_axi_rready(1'b1));
    wire clk50_raw,clk50,locked,resetn;
    clk_wiz_50Mhz clk_wiz_cms_inst (
        .clk_in1(clk125),.resetn(!rst125),.clk_out1(clk50_raw),.locked(locked));
    BUFG clk_50mhz_bufg_inst (.I(clk50_raw),.O(clk50));
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),.RST_ACTIVE_HIGH(0))
        cms_reset (.src_arst(locked),.dest_clk(clk50),.dest_arst(resetn));
    // D8S2 one-time optical initialization. GPR2 is read-only.
    gpio_tap diagnostics(.s3_ready(s3_ready),.clk(clk50),.run(resetn),.rx(rxd),.gp(satellite_gpio),.tx(txd));
endmodule
`timescale 1ns/1ps
// Passive copy of CMS's U26 satellite UART. 50 MHz / 115200, 8E1, LSB first.
module serial_sample(input wire clk, run, serial,
                     output reg valid, output reg [9:0] octet);
    (* ASYNC_REG="TRUE" *) reg [2:0] sync = 3'b111;
    always @(posedge clk) sync <= {sync[1:0], serial};
    reg [8:0] waitclks;
    reg [3:0] state;
    reg [8:0] shift;
    always @(posedge clk) begin
        valid <= 0;
        if (!run) begin
            state <= 0;
            waitclks <= 0;
            shift <= 0;
            octet <= 0;
        end else if (!state) begin
            if (!sync[2]) begin
                waitclks <= 216;
                state <= 1;
            end
        end else if (waitclks!=0) waitclks <= waitclks-1'b1;
        else begin
            waitclks <= 433;
            if (state==1) state <= sync[2] ? 0 : 2;
            else if (state<11) begin
                shift <= {sync[2],shift[8:1]};
                state <= state+1'b1;
            end else begin
                octet <= {^shift,~sync[2],shift[7:0]};
                valid <= 1;
                state <= 0;
            end
        end
    end
endmodule

`timescale 1ns/1ps
`default_nettype none
// Local selects, no arbitrary command/byte or data channel to the controller.
// UART TX is high until a complete single-word AXI request is accepted.
// D8S2 power-up sequencer. All state belongs to the independent 50 MHz domain.
// No traffic can originate from the host, JTAG, or a running 100G datapath.
module s2_init #(parameter integer MS=50000) (
    input wire clk,run,rv, input wire [9:0] rd, output wire tx, output reg busy,
    output wire [31:0] detail,pins,counters,reason, output reg [31:0] ddm0,ddm1
);
    // D8S2 QS01/02 command ROM. First wire byte is at [159:152].
function automatic [159:0] s2_req(input [4:0] k, input cage);
  begin
    case ({cage,k})
      6'd0: s2_req = 160'h7e040040742b020000fdd3da0000000000000000;
      6'd32: s2_req = 160'h7e040040742b020000fdd3da0000000000000000;
      6'd1: s2_req = 160'h7e0600401a4b040200f900003fe1000000000000;
      6'd33: s2_req = 160'h7e0600401a4b040200f900003fe1000000000000;
      6'd2: s2_req = 160'h7e0600401a4b040200f8000118f0000000000000;
      6'd34: s2_req = 160'h7e0600401a4b040200f8000118f0000000000000;
      6'd3: s2_req = 160'h7e04004254692d0001003df90000000000000000;
      6'd35: s2_req = 160'h7e04004254692d0001003df90000000000000000;
      6'd4: s2_req = 160'h7e04004254692d0001012dd80000000000000000;
      6'd36: s2_req = 160'h7e04004254692d0001012dd80000000000000000;
      6'd5: s2_req = 160'h7e080040014a040400f4010001012d5f00000000;
      6'd37: s2_req = 160'h7e080040014a040400f3010101017dbb00000000;
      6'd6: s2_req = 160'h7e080040014a040400f501000100972f00000000;
      6'd38: s2_req = 160'h7e080040014a040400f4010101000a4e00000000;
      6'd7: s2_req = 160'h7e080040014a040400f2010004000f0e00000000;
      6'd39: s2_req = 160'h7e080040014a040400f101010400d6ec00000000;
      6'd8: s2_req = 160'h7e080040014a040400ee01000404c0fb00000000;
      6'd40: s2_req = 160'h7e080040014a040400ed01010404191900000000;
      6'd9: s2_req = 160'h7e0c0040dd8a0408009e0200500003000000548f;
      6'd41: s2_req = 160'h7e0c0040dd8a0408009d0201500003000000c1aa;
      6'd10: s2_req = 160'h7e0c0040dd8a0408008502005016060000007650;
      6'd42: s2_req = 160'h7e0c0040dd8a0408008402015016060000002512;
      6'd11: s2_req = 160'h7e0c0040dd8a040800e10200508040000000b090;
      6'd43: s2_req = 160'h7e0c0040dd8a040800e00201508040000000e3d2;
      6'd12: s2_req = 160'h7e0c0040dd8a040800430200505d010000006009;
      6'd44: s2_req = 160'h7e0c0040dd8a040800420201505d01000000334b;
      6'd13: s2_req = 160'h7e0c0040dd8a040800210200507f01000000127c;
      6'd45: s2_req = 160'h7e0c0040dd8a040800200201507f01000000413e;
      6'd14: s2_req = 160'h7e0c0040dd8a040800a002005000010000003e92;
      6'd46: s2_req = 160'h7e0c0040dd8a0408009f0201500001000000eaa5;
      6'd20: s2_req = 160'h7e0700420d3932000400000000b0680000000000;
      6'd52: s2_req = 160'h7e0700420d3932000401000000c6dc0000000000;
      default: s2_req = 160'd0;
    endcase
  end
endfunction
function automatic [4:0] s2_tx_len(input [4:0] k);
  begin
    case (k)
      5'd0, 5'd3, 5'd4: s2_tx_len = 5'd12;
      5'd1, 5'd2: s2_tx_len = 5'd14;
      5'd20: s2_tx_len = 5'd15;
      5'd5, 5'd6, 5'd7, 5'd8: s2_tx_len = 5'd16;
      5'd9, 5'd10, 5'd11, 5'd12, 5'd13, 5'd14: s2_tx_len = 5'd20;
      default: s2_tx_len = 5'd0;
    endcase
  end
endfunction
function automatic [6:0] s2_rx_len(input [4:0] k);
  begin
    case (k)
      5'd3, 5'd4, 5'd5, 5'd6, 5'd7, 5'd8, 5'd20: s2_rx_len = 7'd12;
      5'd1, 5'd2, 5'd12, 5'd13, 5'd14: s2_rx_len = 7'd13;
      5'd9: s2_rx_len = 7'd15;
      5'd10: s2_rx_len = 7'd18;
      5'd0: s2_rx_len = 7'd52;
      5'd11: s2_rx_len = 7'd76;
      default: s2_rx_len = 7'd0;
    endcase
  end
endfunction
// Absolute RX offset. Dynamic checksum, sensor and transition checks are separate.
function automatic s2_rx_match(input [4:0] k, input [6:0] idx, input [7:0] data);
  begin
    s2_rx_match = 1'b0;
    case (k)
      5'd0: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h2c) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h5b) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h4c) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h02) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h28) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if (data == 8'h03) s2_rx_match = 1'b1;
          7'd11: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd12: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd13: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd14: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd15: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd16: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd17: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd18: if (data == 8'h05) s2_rx_match = 1'b1;
          7'd19: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd20: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd21: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd22: if (data == 8'he8) s2_rx_match = 1'b1;
          7'd23: if (data == 8'h03) s2_rx_match = 1'b1;
          7'd24: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd25: if (data == 8'h00) s2_rx_match = 1'b1;
          default: if (idx < 7'd52) s2_rx_match = 1'b1;
        endcase
      end
      5'd1, 5'd2: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h05) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h43) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h1b) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h01) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if ((data & 8'hea) == 8'h88) s2_rx_match = 1'b1;
          default: if (idx < 7'd13) s2_rx_match = 1'b1;
        endcase
      end
      5'd3, 5'd4: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h42) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h54) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h69) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h2e) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h01) s2_rx_match = 1'b1;
          7'd9: if ((data & 8'he9) == 8'h01) s2_rx_match = 1'b1;
          default: if (idx < 7'd12) s2_rx_match = 1'b1;
        endcase
      end
      5'd5, 5'd6, 5'd7, 5'd8: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h74) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h2b) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd9: if (data == 8'h7b) s2_rx_match = 1'b1;
          7'd10: if (data == 8'h1e) s2_rx_match = 1'b1;
          7'd11: if (data == 8'h95) s2_rx_match = 1'b1;
          default: if (idx < 7'd12) s2_rx_match = 1'b1;
        endcase
      end
      5'd9: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h07) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h2d) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h7b) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h03) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if (data == 8'h11) s2_rx_match = 1'b1;
          7'd12: if ((data & 8'h01) == 8'h00) s2_rx_match = 1'b1;
          default: if (idx < 7'd15) s2_rx_match = 1'b1;
        endcase
      end
      5'd10: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h0a) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h6f) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h2a) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h06) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          default: if (idx < 7'd18) s2_rx_match = 1'b1;
        endcase
      end
      5'd11: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h44) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h69) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h86) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if (data == 8'h11) s2_rx_match = 1'b1;
          7'd11: if ((data & 8'he3) == 8'h80) s2_rx_match = 1'b1;
          7'd30: if (data == 8'h46) s2_rx_match = 1'b1;
          7'd31: if (data == 8'h49) s2_rx_match = 1'b1;
          7'd32: if (data == 8'h4e) s2_rx_match = 1'b1;
          7'd33: if (data == 8'h49) s2_rx_match = 1'b1;
          7'd34: if (data == 8'h53) s2_rx_match = 1'b1;
          7'd35: if (data == 8'h41) s2_rx_match = 1'b1;
          7'd36: if (data == 8'h52) s2_rx_match = 1'b1;
          7'd37: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd38: if (data == 8'h43) s2_rx_match = 1'b1;
          7'd39: if (data == 8'h4f) s2_rx_match = 1'b1;
          7'd40: if (data == 8'h52) s2_rx_match = 1'b1;
          7'd41: if (data == 8'h50) s2_rx_match = 1'b1;
          7'd42: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd43: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd44: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd45: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd50: if (data == 8'h46) s2_rx_match = 1'b1;
          7'd51: if (data == 8'h54) s2_rx_match = 1'b1;
          7'd52: if (data == 8'h4c) s2_rx_match = 1'b1;
          7'd53: if (data == 8'h43) s2_rx_match = 1'b1;
          7'd54: if (data == 8'h39) s2_rx_match = 1'b1;
          7'd55: if (data == 8'h35) s2_rx_match = 1'b1;
          7'd56: if (data == 8'h35) s2_rx_match = 1'b1;
          7'd57: if (data == 8'h39) s2_rx_match = 1'b1;
          7'd58: if (data == 8'h52) s2_rx_match = 1'b1;
          7'd59: if (data == 8'h45) s2_rx_match = 1'b1;
          7'd60: if (data == 8'h50) s2_rx_match = 1'b1;
          7'd61: if (data == 8'h4d) s2_rx_match = 1'b1;
          7'd62: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd63: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd64: if (data == 8'h20) s2_rx_match = 1'b1;
          7'd65: if (data == 8'h20) s2_rx_match = 1'b1;
          default: if (idx < 7'd76) s2_rx_match = 1'b1;
        endcase
      end
      5'd12: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h05) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h43) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h1b) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h01) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if ((data & 8'h01) == 8'h00) s2_rx_match = 1'b1;
          default: if (idx < 7'd13) s2_rx_match = 1'b1;
        endcase
      end
      5'd13: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h05) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h43) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h1b) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h01) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if (data == 8'h00) s2_rx_match = 1'b1;
          default: if (idx < 7'd13) s2_rx_match = 1'b1;
        endcase
      end
      5'd14: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h05) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h40) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h43) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h1b) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h01) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h80) s2_rx_match = 1'b1;
          7'd10: if (data == 8'h11) s2_rx_match = 1'b1;
          default: if (idx < 7'd13) s2_rx_match = 1'b1;
        endcase
      end
      5'd20: begin
        case (idx)
          7'd0: if (data == 8'h7e) s2_rx_match = 1'b1;
          7'd1: if (data == 8'h04) s2_rx_match = 1'b1;
          7'd2: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd3: if (data == 8'h42) s2_rx_match = 1'b1;
          7'd4: if (data == 8'h54) s2_rx_match = 1'b1;
          7'd5: if (data == 8'h69) s2_rx_match = 1'b1;
          7'd6: if (data == 8'h33) s2_rx_match = 1'b1;
          7'd7: if (data == 8'h00) s2_rx_match = 1'b1;
          7'd8: if (data == 8'h01) s2_rx_match = 1'b1;
          7'd9: if (data == 8'h11) s2_rx_match = 1'b1;
          default: if (idx < 7'd12) s2_rx_match = 1'b1;
        endcase
      end
      default: s2_rx_match = 1'b0;
    endcase
  end
endfunction

    function automatic [15:0] crc_byte(input [15:0] prev,input [7:0] data);
        integer i;
        reg [15:0] tmp;
        begin
            tmp=prev^{data,8'b0};
            for (i=0;i<8;i=i+1)
                tmp=tmp[15] ? ((tmp<<1)^16'h1021) : (tmp<<1);
            crc_byte=tmp;
        end
    endfunction
    localparam [2:0] DELAY=0, RECEIVE=1, CHECK=2, PASS=3, HALT=4, FAIL=5;
    reg [2:0] phase;
    reg cage,changed;
    reg [1:0] good,switched,restored,tries;
    reg [5:0] step;
    reg [7:0] issued,retries,writes,errors;
    reg [7:0] gpio0,gpio1,initial0,initial1;
    reg [7:0] err;
    reg [31:0] last_error;
    reg [4:0] key;
    wire [7:0] mine = cage ? gpio1 : gpio0;
    wire [7:0] other = cage ? gpio0 : gpio1;
    wire [4:0] local_pins = cage ? 5'd2 : 5'd1;
    wire [4:0] peer_pins = cage ? 5'd1 : 5'd2;
    // Board returns active assertions in the raw read. CMS reports pin levels.
    function automatic [3:0] physical(input [7:0] val);
        physical = {~val[3],~val[0],val[2],~val[1]};
    endfunction
    always @* begin
        case(step)
            0: key=0;
            1,7,17,22,32,35: key=peer_pins;
            2,5,8,18,20,23,33,36,38,40: key=local_pins;
            3: key=cage ? 3 : 4;
            4,9,19,24,34,37: key=cage ? 4 : 3;
            6: key=5;  // select this cage
            10,25: key=14;
            11,26: key=9;
            12,27: key=10;
            13,28: key=12;
            14,29: key=13;
            15,30: key=11;
            16,31: key=20;
            21: key=7; // deassert LPMode
            39: key=8; // undo our change only after new, matching pin reads
            default: key=31;
        endcase
    end
    wire is_write = (key==5 || key==7 || key==8);
    wire is_cms = (key==3 || key==4 || key==20);
    wire [6:0] reply_len=s2_rx_len(key);
    assign detail={8'h52,phase,cage,step,key,changed,restored,switched,good,tries};
    assign pins={initial1,initial0,gpio1,gpio0};
    assign counters={errors,writes,retries,issued};
    assign reason=last_error;

    // Transmit exactly one constant request. 434 clocks per bit, 8E1.
    reg [159:0] packet;
    reg [4:0] left;
    reg [3:0] pos;
    reg [8:0] baud;
    reg [10:0] bits;
    reg [15:0] divider;
    reg [12:0] wait_ms,watch_ms;
    wire tick=(divider==MS-1);
    reg [4:0] quiet_ms;
    // A stale last-minute read must not entitle a delayed or noisy write.
    wire eligible = !is_write ||
        (key==5 && !mine[0] && (mine&8'hea)==8'h88) ||
        (key==7 && (mine&8'hef)==8'h8d && !changed && issued<=80) ||
        (key==8 && (mine&8'hef)==8'h89 && changed);
    wire reserve = changed && step<35 && issued>=94;
    wire start = run && phase==DELAY && !reserve && wait_ms==0 && !busy && !rv &&
                 (&quiet_ms) && issued<100 && eligible && reply_len!=0 &&
                 (!is_write || watch_ms<500);
    assign tx = busy ? bits[0] : 1'b1;
    always @(posedge clk) begin
        if (!run) begin
            busy<=0; bits<=11'h7ff; left<=0; pos<=0; baud<=0; packet<=0;
        end else if (!busy) begin
            if (start) begin busy<=1; left<=s2_tx_len(key); packet<=s2_req(key,cage); end
        end else if (baud!=0) baud<=baud-1'b1;
        else if (pos!=0) begin
            baud<=433; pos<=pos-1'b1; bits<={1'b1,bits[10:1]};
        end else if (left!=0) begin
            bits<={1'b1,^packet[159:152],packet[159:152],1'b0};
            packet<={packet[151:0],8'h00}; baud<=433; pos<=10; left<=left-1'b1;
        end else busy<=0;
    end

    // Isolated receive window. Check both CRC residues, framing and checksum.
    reg [6:0] ix;
    reg [15:0] crc,temperature,voltage,base_hash,original_hash;
    reg [7:0] inner,ccsum,value;
    reg malformed;
    wire [7:0] b=rd[7:0];
    wire [15:0] next_crc=crc_byte(crc,b);
    always @(posedge clk) begin
        if (!run || start) begin
            ix<=0; crc<=0; inner<=0; ccsum<=0; value<=0;
            temperature<=0; voltage<=0; malformed<=0; base_hash<=0;
        end else if (phase==RECEIVE && rv) begin
            ix<=ix+1'b1;
            crc<=next_crc;
            if (busy || |rd[9:8] || !s2_rx_match(key,ix,b)) malformed<=1;
            if (ix==5 && next_crc!=0) malformed<=1;
            if (ix>=6 && ix<reply_len-2) inner<=inner+b;
            if (ix==(is_cms?9:10)) value<=b;
            if (key==10) case (ix)
                10: temperature[15:8]<=b;
                11: temperature[7:0]<=b;
                14: voltage[15:8]<=b;
                15: voltage[7:0]<=b;
                default: ;
            endcase
            if (key==11 && ix>=10 && ix<=73) begin
                base_hash<=crc_byte(base_hash,b);
                if (ix==73) begin if (ccsum!=b) malformed<=1; end
                else ccsum<=ccsum+b;
            end
        end
    end

    // Every new request depends on a completely accepted previous response.
    // Peer comparisons ignore only the asynchronous IntL line.
    always @* begin
        err=0;
        if (malformed || ix!=reply_len) err=1;
        else if (crc!=0 || (!is_cms && inner!=8'hff)) err=2;
        else if (key==10 && (temperature==0 || temperature>=16'd15360 ||
                             voltage<16'd31350 || voltage>16'd34650)) err=3;
        else if (step==30 && base_hash!=original_hash) err=4;
        else if ((key==1 || key==2) && (cage || step>2) &&
                 ((value^(key==local_pins ? mine : other)) & 8'hef)!=0) err=5;
        else if ((key==3 || key==4) &&
                 physical(step==3 ? other : mine)!=value[3:0]) err=6;
        else if (step==34 && (mine&8'hef)!=8'h89) err=7;
    end

    always @(posedge clk) begin
        if (!run) begin divider<=0; quiet_ms<=0; end
        else begin
            if (tick) divider<=0; else divider<=divider+1'b1;
            if (rv || busy || start) quiet_ms<=0;
            else if (tick && !(&quiet_ms)) quiet_ms<=quiet_ms+1'b1;
        end
    end
    always @(posedge clk) begin
        if (!run) begin
            phase<=DELAY; wait_ms<=5500; watch_ms<=0; cage<=0; step<=0;
            changed<=0; tries<=0; good<=0; switched<=0; restored<=0;
            gpio0<=0; gpio1<=0; initial0<=0; initial1<=0; ddm0<=0; ddm1<=0;
            errors<=0; writes<=0; issued<=0; retries<=0; last_error<=0; original_hash<=0;
        end else case (phase)
            DELAY: begin
                if (tick && wait_ms!=0) wait_ms<=wait_ms-1'b1;
                if (tick && wait_ms==0) watch_ms<=watch_ms+1'b1;
                if (reserve) begin
                    // Retain six requests for steps 35 through 40 on a noisy bus.
                    last_error<={8'hfd,cage,step,key,4'd0,issued};
                    errors<=errors+1'b1; step<=35; wait_ms<=800; watch_ms<=0; tries<=0;
                end else if (start) begin
                    phase<=RECEIVE; watch_ms<=0; issued<=issued+1'b1;
                    if (is_write) writes<=writes+1'b1;
                end else if (!eligible || issued>=100 || reply_len==0 ||
                             watch_ms>=2000 || (is_write && (watch_ms>=500 || rv))) begin
                    last_error<={8'hfe,cage,step,key,4'd0,issued};
                    errors<=errors+1'b1; phase<=HALT;
                end
            end
            RECEIVE: begin
                if (tick) watch_ms<=watch_ms+1'b1;
                if ((rv && ix==reply_len-1) || watch_ms>=1200) phase<=CHECK;
            end
            CHECK: begin
                watch_ms<=0;
                if (err!=0) begin
                    last_error<={err,cage,step,key,4'd0,issued};
                    errors<=errors+1'b1; phase<=FAIL;
                end else begin
                    phase<=DELAY; step<=step+1'b1; tries<=0; wait_ms<=60;
                    if (key==1) gpio0<=value;
                    if (key==2) gpio1<=value;
                    if (key==10) begin
                        if (!cage) ddm0<={temperature,voltage};
                        else ddm1<={temperature,voltage};
                    end
                    case(step)
                        1: if(!cage) initial1<=value;
                        2: if(!cage) initial0<=value;
                        5: if(value[0]) step<=7; // already selected
                        6: begin
                            wait_ms<=4800;
                            if (cage) gpio1[0]<=1; else gpio0[0]<=1;
                        end
                        15: original_hash<=base_hash;
                        20: if (!value[2]) step<=22; // already normal
                        21: begin
                            wait_ms<=2300; changed<=1; switched[cage]<=1;
                            if (cage) gpio1[2]<=0; else gpio0[2]<=0;
                        end
                        34: begin
                            good[cage]<=1; changed<=0;
                            if (cage) begin phase<=PASS; step<=34; end
                            else begin step<=1; cage<=1; end
                        end
                        39: begin
                            wait_ms<=1600;
                            if (cage) gpio1[2]<=1; else gpio0[2]<=1;
                        end
                        40: begin restored[cage]<=1; phase<=HALT; step<=40; end
                        default: ;
                    endcase
                end
            end
            FAIL: begin
                // No automatic replay of any write, including a missing ACK.
                if (is_write || step>=35) phase<=HALT;
                else if (tries<2) begin
                    retries<=retries+1'b1; tries<=tries+1'b1;
                    phase<=DELAY; wait_ms<=2200; watch_ms<=0;
                end else if (changed) begin
                    // Reconfirm both cages and the local pins before rollback.
                    step<=35; phase<=DELAY; wait_ms<=800; tries<=0; watch_ms<=0;
                end else phase<=HALT;
            end
            PASS: phase<=PASS;
            default: phase<=HALT;
        endcase
    end
endmodule

module gpio_tap(input wire clk, run, rx, input wire [1:0] gp, output wire tx, output reg s3_ready=0);
    wire [31:0] awaddr, wdata, araddr;
    wire [7:0] awlen, arlen;
    wire [3:0] wstrb;
    wire awvalid, awid, wvalid, wlast, bready, arvalid, arid, rready;

    reg aheld, wheld, bid, bvalid;
    wire fail=1'b1; // all writes get SLVERR, with no action
    wire ready_a = !aheld && !bvalid;
    wire ready_w = !wheld && !bvalid;
    always @(posedge clk) begin
        if (!run) begin aheld<=0; wheld<=0; bid<=0; bvalid<=0; end
        else begin
            if (awvalid && ready_a) begin aheld<=1; bid<=awid; end
            if (wvalid && ready_w) wheld<=1;
            if (aheld && wheld) begin aheld<=0; wheld<=0; bvalid<=1; end
            else if (bvalid && bready) bvalid<=0;
        end
    end
    wire [31:0] detail, pins, ddm0, ddm1, counters, reason;
    wire busy, rv, tv;
    wire [9:0] rd,td;
    serial_sample receive(.clk(clk),.run(run),.serial(rx),.valid(rv),.octet(rd));
    serial_sample observe(.clk(clk),.run(run),.serial(tx),.valid(tv),.octet(td));
    (* ASYNC_REG="TRUE" *) reg [1:0] g1=0, g2=0;
    always @(posedge clk) begin g1<=gp; g2<=g1; end

    always @(posedge clk) s3_ready<=run && (detail[23:21]==3'd3) && (&detail[3:2]);
    s2_init auto_optics(.clk(clk), .run(run), .rv(rv), .rd(rd), .tx(tx), .busy(busy),
        .detail(detail), .pins(pins), .ddm0(ddm0), .ddm1(ddm1), .counters(counters), .reason(reason));
    reg [31:0] ticks;
    reg [12:0] fill;
    reg [31:0] n_rx,n_tx,errors;
    reg pend;
    reg [9:0] queued;
    wire [9:0] active=tv ? td : (pend ? queued : rd);
    wire [1:0] source=tv ? 2'b01 : 2'b10;
    wire [31:0] event_word={source,g2,active[9:8],ticks[25:8],active[7:0]};
    wire record=tv|rv|pend;
    (* ram_style="block" *) reg [31:0] logmem[0:4095];
    always @(posedge clk) begin
        if (run && record && !fill[12]) logmem[fill[11:0]]<=event_word;
    end
    always @(posedge clk) begin
        if (!run) begin
            fill<=0; n_rx<=0; n_tx<=0; errors<=0; ticks<=0; pend<=0; queued<=0;
        end else begin
            ticks<=ticks+1'b1; pend<=tv && rv;
            if (rv) begin n_rx<=n_rx+1'b1; queued<=rd; end
            if (tv) n_tx<=n_tx+1'b1;
            if (record && (|active[9:8] || fill[12])) errors<=errors+1'b1;
            if (record && !fill[12]) fill<=fill+1'b1;
        end
    end
    reg [7:0] remaining;
    reg id;
    reg [1:0] phase;
    reg [31:0] ptr,ramdata,header;
    always @(posedge clk) if (phase==1) ramdata<=logmem[ptr[13:2]];
    always @(posedge clk) begin
        if (!run) begin phase<=0; remaining<=0; ptr<=0; id<=0; header<=0; end
        else case (phase)
            0: if (arvalid) begin
                id<=arid; ptr<=araddr; remaining<=arlen; phase<=1;
            end
            1: begin
                case(ptr[7:2])
                    0: header<=32'h47505232; // GPR2
                    1: header<={19'd0,fill};
                    2: header<=n_tx;
                    3: header<=n_rx;
                    4: header<=errors;
                    5: header<=detail;
                    6: header<=ticks;
                    7: header<=32'habcdfed0;
                    8: header<=pins;
                    9: header<=ddm0;
                    10: header<=ddm1;
                    11: header<=counters;
                    12: header<=reason;
                    13: header<={29'b0,busy,g2};
                    default: header<=0;
                endcase
                phase<=2;
            end
            2: if (rready) begin
                if (remaining==0) phase<=0;
                else begin ptr<=ptr+4; remaining<=remaining-1'b1; phase<=1; end
            end
            default: phase<=0;
        endcase
    end
    trace_axi history(
        .aclk(clk),.aresetn(run),
        .m_axi_awvalid(awvalid),.m_axi_awid(awid),.m_axi_awaddr(awaddr),.m_axi_awlen(awlen),
        .m_axi_awready(ready_a),.m_axi_wready(ready_w),.m_axi_wstrb(wstrb),.m_axi_wdata(wdata),
        .m_axi_wlast(wlast),.m_axi_wvalid(wvalid),.m_axi_bready(bready),
        .m_axi_bid(bid),.m_axi_bresp({fail,1'b0}),.m_axi_bvalid(bvalid),
        .m_axi_araddr(araddr),.m_axi_arid(arid),.m_axi_arlen(arlen),
        .m_axi_arvalid(arvalid),.m_axi_arready(phase==0),
        .m_axi_rid(id),.m_axi_rdata(ptr[20]?ramdata:header),.m_axi_rresp(2'b00),
        .m_axi_rlast(remaining==0),.m_axi_rvalid(phase==2),.m_axi_rready(rready)
    );
endmodule

`default_nettype wire
