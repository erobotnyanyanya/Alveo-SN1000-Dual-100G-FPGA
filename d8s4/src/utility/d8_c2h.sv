// *************************************************************************
//
// Copyright 2020 Xilinx, Inc.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// *************************************************************************
`default_nettype none
`timescale 1ns/1ps
// D8 single-queue C2H. No single-entry RR pointer or queue arbitration.
module d8_c2h (
  input wire epoch, start_marker,
  output wire marker_done, marker_fail,
  input wire [7:0] qsts_op,
  input wire [63:0] qsts_data,
  input wire [12:0] qsts_qid,
  input wire [2:0] qsts_port_id,
  input wire  qsts_vld,
  input wire     s_axis_c2h_tvalid,
  input wire [512-1:0] s_axis_c2h_tdata,
  input wire     s_axis_c2h_tlast,
  input wire  [16-1:0] s_axis_c2h_tuser_size,
  input wire  [11-1:0] s_axis_c2h_tuser_qid,
  output wire    s_axis_c2h_tready,

  output wire                        m_axis_qdma_c2h_tvalid,
  output wire                [511:0] m_axis_qdma_c2h_tdata,
  output wire                 [31:0] m_axis_qdma_c2h_tcrc,
  output wire                        m_axis_qdma_c2h_tlast,
  output wire                        m_axis_qdma_c2h_ctrl_marker,
  output wire                  [2:0] m_axis_qdma_c2h_ctrl_port_id,
  output wire                  [6:0] m_axis_qdma_c2h_ctrl_ecc,
  output wire                 [15:0] m_axis_qdma_c2h_ctrl_len,
  output wire                 [10:0] m_axis_qdma_c2h_ctrl_qid,
  output wire                        m_axis_qdma_c2h_ctrl_has_cmpt,
  output reg              [5:0] m_axis_qdma_c2h_mty,
  input wire                         m_axis_qdma_c2h_tready,

  output wire                        m_axis_qdma_cpl_tvalid,
  output wire                [511:0] m_axis_qdma_cpl_tdata,
  output wire                  [1:0] m_axis_qdma_cpl_size,
  output wire                 [15:0] m_axis_qdma_cpl_dpar,
  output wire                 [10:0] m_axis_qdma_cpl_ctrl_qid,
  output wire                  [1:0] m_axis_qdma_cpl_ctrl_cmpt_type,
  output wire                 [15:0] m_axis_qdma_cpl_ctrl_wait_pld_pkt_id,
  output wire                  [2:0] m_axis_qdma_cpl_ctrl_port_id,
  output wire                        m_axis_qdma_cpl_ctrl_marker,
  output wire                        m_axis_qdma_cpl_ctrl_user_trig,
  output wire                  [2:0] m_axis_qdma_cpl_ctrl_col_idx,
  output wire                  [2:0] m_axis_qdma_cpl_ctrl_err_idx,
  output wire                        m_axis_qdma_cpl_ctrl_no_wrb_marker,
  input wire                         m_axis_qdma_cpl_tready,

  output wire                        c2h_status_valid,
  output wire                 [15:0] c2h_status_bytes,
  output wire                  [1:0] c2h_status_func_id,

  input wire                         axis_aclk,
  input wire                         axil_aresetn
);

  wire                     axis_c2h_tvalid, inject;
  wire [511:0] axis_c2h_tdata=inject ? 512'd0 : s_axis_c2h_tdata;
  wire axis_c2h_tlast=inject ? 1'b1 : s_axis_c2h_tlast;
  wire [15:0] axis_c2h_tuser_size=inject ? 16'd64 : s_axis_c2h_tuser_size;
  wire [10:0] axis_c2h_tuser_qid=inject ? 11'd0 : s_axis_c2h_tuser_qid;
  wire                     axis_c2h_tready;

  wire                     crc32_en;
  wire             [511:0] crc32_data;
  wire              [31:0] crc32_out;

  wire              [56:0] c2h_ecc_data;
  wire               [6:0] c2h_ecc;

  reg               [15:0] pkt_pld_id;

  // 44b FIFO data: marker + 11b qid + 16b pkt_id + 16b size
  wire                     cpl_fifo_wr_en;
  wire              [43:0] cpl_fifo_din;
  wire                     cpl_fifo_rd_en;
  wire              [43:0] cpl_fifo_dout;
  wire                     cpl_fifo_empty;
  wire                     cpl_fifo_full;

  assign s_axis_c2h_tready = !inject && axis_c2h_tready && !cpl_fifo_full;
  assign axis_c2h_tvalid = (inject || s_axis_c2h_tvalid) && !cpl_fifo_full;

  axi_stream_register_slice #(
    .TDATA_W (512),
    .TUSER_W (1 + 16 + 11),
    .MODE    ("forward")
  ) slice_inst (
    .s_axis_tvalid (axis_c2h_tvalid),
    .s_axis_tdata  (axis_c2h_tdata),
    .s_axis_tkeep  ({64{1'b1}}),
    .s_axis_tlast  (axis_c2h_tlast),
    .s_axis_tid    (8'd0),
    .s_axis_tdest  (4'd0),
    .s_axis_tuser  ({inject, axis_c2h_tuser_size, axis_c2h_tuser_qid}),
    .s_axis_tready (axis_c2h_tready),

    .m_axis_tvalid (m_axis_qdma_c2h_tvalid),
    .m_axis_tdata  (m_axis_qdma_c2h_tdata),
    .m_axis_tkeep  (),
    .m_axis_tlast  (m_axis_qdma_c2h_tlast),
    .m_axis_tid    (),
    .m_axis_tdest  (),
    .m_axis_tuser  ({m_axis_qdma_c2h_ctrl_marker, m_axis_qdma_c2h_ctrl_len, m_axis_qdma_c2h_ctrl_qid}),
    .m_axis_tready (m_axis_qdma_c2h_tready),

    .aclk          (axis_aclk),
    .aresetn       (axil_aresetn)
  );

  always @(posedge axis_aclk) begin
    if (~axil_aresetn) begin
      m_axis_qdma_c2h_mty <= 0;
    end
    else if (axis_c2h_tvalid && axis_c2h_tready) begin
       m_axis_qdma_c2h_mty <= (axis_c2h_tlast) ? (axis_c2h_tuser_size[5:0] == 0) ? 0 : (64 - axis_c2h_tuser_size[5:0]) : 0;
    end
  end

  assign m_axis_qdma_c2h_tcrc          = crc32_out;
  d8_marker marker_fsm (
    .clk(axis_aclk), .rstn(axil_aresetn), .epoch(epoch), .request(start_marker),
    .accepted(inject && axis_c2h_tvalid && axis_c2h_tready),
    .payload(cpl_fifo_wr_en && m_axis_qdma_c2h_ctrl_marker),
    .completion(cpl_fifo_rd_en && m_axis_qdma_cpl_ctrl_marker),
    .next_id(pkt_pld_id + 16'd1), .qvalid(qsts_vld), .opcode(qsts_op),
    .qid(qsts_qid), .port_id(qsts_port_id), .data(qsts_data),
    .inject(inject), .done(marker_done), .failed(marker_fail));
  assign m_axis_qdma_c2h_ctrl_port_id  = 0;
  assign m_axis_qdma_c2h_ctrl_has_cmpt = 1'b1;
  assign m_axis_qdma_c2h_ctrl_ecc      = c2h_ecc;

  assign crc32_en   = axis_c2h_tvalid && axis_c2h_tready;
  assign crc32_data = axis_c2h_tdata;

  crc32 crc32_inst (
    .crc_en  (crc32_en),
    .data_in (crc32_data),
    .crc_out (crc32_out),
    .clk     (axis_aclk),
    .rst     (~axil_aresetn)
  );

  assign c2h_ecc_data[56:33] = 24'h0; // reserved
  assign c2h_ecc_data[32]    = 1'b1;  // c2h_ctrl_has_cmpt
  assign c2h_ecc_data[31]    = inject;  // c2h_ctrl_marker
  assign c2h_ecc_data[30:28] = 3'h0;  // c2h_ctrl_port_id
  assign c2h_ecc_data[27]    = 1'b0;  // reserved
  assign c2h_ecc_data[26:16] = axis_c2h_tuser_qid;
  assign c2h_ecc_data[15:0]  = axis_c2h_tuser_size;

  qdma_subsystem_c2h_ecc ecc_inst (
    .ecc_data_in     (c2h_ecc_data),
    .ecc_data_out    (),
    .ecc_chkbits_out (c2h_ecc),

    .ecc_clk         (axis_aclk),
    .ecc_clken       (crc32_en),
    .ecc_reset       (~axil_aresetn)
  );

  // Note that packet ID is only incremented when the packet has actually been
  // received by QDMA.  Thus it samples the "m_axis_*" signals.
  always @(posedge axis_aclk) begin
    if (~axil_aresetn) begin
      pkt_pld_id <= 0;
    end
    else if (m_axis_qdma_c2h_tvalid && m_axis_qdma_c2h_tlast && m_axis_qdma_c2h_tready) begin
      pkt_pld_id <= pkt_pld_id + 1;
    end
  end

  // This FIFO stores completion information, including packet length, packet ID
  // and queue ID.  When the FIFO becomes nearly full, the arbitration is paused.
  xpm_fifo_sync #(
    .DOUT_RESET_VALUE    ("0"),
    .ECC_MODE            ("no_ecc"),
    .FIFO_MEMORY_TYPE    ("auto"),
    .FIFO_READ_LATENCY   (1),
    .FIFO_WRITE_DEPTH    (512),
    .READ_DATA_WIDTH     (44), // {marker, qid, pkt_id, size}
    .READ_MODE           ("fwft"),
    .WRITE_DATA_WIDTH    (44),
    .PROG_FULL_THRESH    (512-5) // Note that there is a one cycle delay along the datapath due to the 
		                 // AXI register slice instantiated above.  The prog_full here is 
		                 // used instead to provide necessary early reaction time in case this
		                 // fifo nears full.  DEPTH-5 is specied for the prog_full threshold 
		                 // based on the values that are allowed when using FWFT mode of xpm_fifo_sync.
  ) cpl_fifo_inst (
    .wr_en         (cpl_fifo_wr_en),
    .din           (cpl_fifo_din),
    .wr_ack        (),
    .rd_en         (cpl_fifo_rd_en),
    .data_valid    (),
    .dout          (cpl_fifo_dout),

    .wr_data_count (),
    .rd_data_count (),

    .empty         (cpl_fifo_empty),
    .full          (), // Moved to prog_full (see note above)
    .almost_empty  (),
    .almost_full   (),
    .overflow      (),
    .underflow     (),
    .prog_empty    (),
    .prog_full     (cpl_fifo_full),
    .sleep         (1'b0),

    .sbiterr       (),
    .dbiterr       (),
    .injectsbiterr (1'b0),
    .injectdbiterr (1'b0),

    .wr_clk        (axis_aclk),
    .rst           (~axil_aresetn),
    .rd_rst_busy   (),
    .wr_rst_busy   ()
  );

  assign cpl_fifo_wr_en = m_axis_qdma_c2h_tvalid && m_axis_qdma_c2h_tlast && m_axis_qdma_c2h_tready;
  assign cpl_fifo_din   = {m_axis_qdma_c2h_ctrl_marker, m_axis_qdma_c2h_ctrl_qid, 16'(pkt_pld_id + 1), m_axis_qdma_c2h_ctrl_len};
  assign cpl_fifo_rd_en = m_axis_qdma_cpl_tvalid && m_axis_qdma_cpl_tready;

  assign m_axis_qdma_cpl_tvalid               = ~cpl_fifo_empty;
  assign m_axis_qdma_cpl_tdata[511:256]       = 0;
  assign m_axis_qdma_cpl_tdata[255:128]       = 0;
  assign m_axis_qdma_cpl_tdata[127:64]        = 0;
  assign m_axis_qdma_cpl_tdata[63:32]         = cpl_fifo_dout[31:0];
  assign m_axis_qdma_cpl_tdata[31:0] = cpl_fifo_dout[43] ?
      {8'd0,5'b10101,cpl_fifo_dout[31:16],3'b000} : {5'd0,cpl_fifo_dout[42:32],16'd0};

  assign m_axis_qdma_cpl_ctrl_no_wrb_marker   = cpl_fifo_dout[43];
  assign m_axis_qdma_cpl_ctrl_col_idx         = 0;
  assign m_axis_qdma_cpl_ctrl_err_idx         = 0;
  assign m_axis_qdma_cpl_ctrl_qid             = cpl_fifo_dout[42:32];
  assign m_axis_qdma_cpl_ctrl_marker          = cpl_fifo_dout[43];
  assign m_axis_qdma_cpl_ctrl_cmpt_type       = 2'b11;  //regular mode
  assign m_axis_qdma_cpl_ctrl_user_trig       = 1'b0;
  assign m_axis_qdma_cpl_ctrl_port_id         = 0;
  assign m_axis_qdma_cpl_size                 = 2'b00; // 8B completion packet
  assign m_axis_qdma_cpl_ctrl_wait_pld_pkt_id = cpl_fifo_dout[31:16];
  generate for (genvar i = 0; i < 16; i = i + 1) begin
    assign m_axis_qdma_cpl_dpar[i] = ~(^m_axis_qdma_cpl_tdata[(i*32) +: 32]);
  end
  endgenerate

  // C2H status update
  assign c2h_status_valid = !inject && axis_c2h_tvalid && axis_c2h_tlast && axis_c2h_tready;
  assign c2h_status_bytes = axis_c2h_tuser_size;
  assign c2h_status_func_id=2'd0;
endmodule
`resetall

// One marker per drain epoch. All signals use the local QDMA AXIS clock.
// The host must independently check queue errors and writeback ownership.
module d8_marker #(
    parameter integer WATCH=23
)(
    input wire clk, rstn, epoch, request, accepted, payload, completion,
    input wire [15:0] next_id,
    input wire qvalid,
    input wire [7:0] opcode,
    input wire [12:0] qid,
    input wire [2:0] port_id,
    input wire [63:0] data,
    output wire inject, done, failed
);
    localparam [2:0] IDLE=0, SEND=1, PAYLOAD=2, CPL=3, WAIT_RSP=4, ACK=5, BAD=6;
    reg [2:0] state=IDLE;
    reg [WATCH-1:0] age=0;
    reg [23:0] token=0;
    wire response=qvalid && opcode==0;
    wire matching=qid==0 && port_id==0 && data[26:3]==token && data[2:0]==0;
    wire busy=state==SEND || state==PAYLOAD || state==CPL || state==WAIT_RSP;
    assign inject=state==SEND;
    assign done=state==ACK && !response;
    assign failed=state==BAD;

    always @(posedge clk) begin
        if (!rstn) begin
            state<=IDLE;
            age<=0;
            token<=0;
        end else begin
            if (!busy) age<=0;
            else if (!(&age)) age<=age+1'b1;
            // No response can authorize a later request. Any unexpected
            // CMPT response in this single-queue endpoint poisons the epoch.
            if (state==BAD || (busy && (&age)) ||
                (response && (!matching || !(state==WAIT_RSP || (state==CPL && completion)))))
                state<=BAD;
            else case (state)
                IDLE: if (request) state<=SEND;
                SEND: if (accepted) state<=PAYLOAD;
                PAYLOAD: if (payload) begin
                    token<={5'b10101,next_id,3'b000};
                    state<=CPL;
                end
                CPL: if (completion) state<=response ? ACK : WAIT_RSP;
                WAIT_RSP: if (response) state<=ACK;
                ACK: if (!epoch) state<=IDLE;
                default: state<=BAD;
            endcase
        end
    end
endmodule

