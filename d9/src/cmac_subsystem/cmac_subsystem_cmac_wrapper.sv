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
`timescale 1ns/1ps
module cmac_subsystem_cmac_wrapper #(
  parameter int CMAC_ID = 0
) (
  input    [3:0] gt_rxp,
  input    [3:0] gt_rxn,
  output   [3:0] gt_txp,
  output   [3:0] gt_txn,

  input          s_axil_awvalid,
  input   [31:0] s_axil_awaddr,
  output         s_axil_awready,
  input          s_axil_wvalid,
  input   [31:0] s_axil_wdata,
  output         s_axil_wready,
  output         s_axil_bvalid,
  output   [1:0] s_axil_bresp,
  input          s_axil_bready,
  input          s_axil_arvalid,
  input   [31:0] s_axil_araddr,
  output         s_axil_arready,
  output         s_axil_rvalid,
  output  [31:0] s_axil_rdata,
  output   [1:0] s_axil_rresp,
  input          s_axil_rready,

  output         m_axis_rx_tvalid,
  output [511:0] m_axis_rx_tdata,
  output  [63:0] m_axis_rx_tkeep,
  output         m_axis_rx_tlast,
  output         m_axis_rx_tuser_err,

  input          s_axis_tx_tvalid,
  input  [511:0] s_axis_tx_tdata,
  input   [63:0] s_axis_tx_tkeep,
  input          s_axis_tx_tlast,
  input          s_axis_tx_tuser_err,
  output         s_axis_tx_tready,

  input          gt_refclk_p,
  input          gt_refclk_n,
`ifdef __au45n__
  input          dual0_gt_ref_clk_p,
  input          dual0_gt_ref_clk_n,
  input          dual1_gt_ref_clk_p,
  input          dual1_gt_ref_clk_n,
`endif
  output         cmac_clk,
  input          cmac_sys_reset,

  input wire fabric_request,
  output wire fabric_live,
  input wire fabric_tx_valid, fabric_tx_last,
  input wire [511:0] fabric_tx_data,
  input wire [63:0] fabric_tx_keep,
  output wire fabric_tx_ready,
  output wire fabric_rx_valid, fabric_rx_last, fabric_rx_err,
  output wire [511:0] fabric_rx_data,
  output wire [63:0] fabric_rx_keep,
  input wire s3_measure, s3_pulse,
  output wire [255:0] s3_data,
  output wire s3_valid, s3_rx, s3_tx, s3_lock,
  input wire n6_opt_clk,n6_opt_rst,n6_host_enabled,n6_host_link,n6_test_inhibit,
  output wire n6_arm_o,n6_tick_o,n6_alive_o,n6_link_o,
  output wire n6_host_mac,
  output wire c4_mac_sent,
  input [9:0] temperature,
  input          axil_aclk
);

  // N6. The appended CMAC instantiations are from the CERN-OHL-S-2.0
  // OPT6 sources in sn1000_dual100g. Keep the original shell AXIS slices.
  wire clk125 = n6_opt_clk;
  wire [1:0] near_loop = 2'b00;
  wire rx_restart = (CMAC_ID==0) ? s3_pulse : 1'b0;
  wire fec_enable = 1'b1;
  reg [17:0] startup = 0;
  reg temp_seen = 0;
  always @(posedge clk125) begin
      if (n6_opt_rst) begin startup <= 0; temp_seen <= 0; end
      else begin
          if (temperature != 0 && temperature != 10'h3ff) temp_seen <= 1;
          if (temp_seen && !(&startup)) startup <= startup + 1'b1;
      end
  end
  (* DONT_TOUCH = "TRUE" *) reg sys_reset = 1'b1;
  always @(posedge clk125) sys_reset <= n6_opt_rst || !(&startup);
  reg [3:0] guard_count = 0;
  (* DONT_TOUCH = "TRUE" *) reg wrapper_hold = 1'b1;
  always @(posedge clk125) begin
      if (n6_opt_rst || sys_reset) begin
          guard_count <= 0;
          wrapper_hold <= 1;
      end else if (guard_count < 8) begin
          guard_count <= guard_count + 1'b1;
          wrapper_hold <= (guard_count != 7);
      end
  end
  wire mac_clk, rx_reset, tx_reset, rx_status, aligned, hi_ber, local_fault, remote_fault;
  wire fec_corrected, fec_uncorrected, rx_good, tx_underflow, tx_overflow, cw_inc;
  wire [2:0] bad_fcs;
  wire [47:0] lane_status;
  wire [11:0] symbol_inc;
  wire [7:0] lane_map;
  wire tx_ready_mac, rx_valid_mac;
  assign cmac_clk = mac_clk;
  wire mac_reset;
  xpm_cdc_async_rst #(.DEST_SYNC_FF(4), .INIT_SYNC_FF(1), .RST_ACTIVE_HIGH(1))
      reset_sync (.src_arst(wrapper_hold), .dest_clk(mac_clk), .dest_arst(mac_reset));
  // Dual ownership. The PCIe side has priority; lab traffic cannot restart
  // after a host link or reset until both local VIO run bits have been cleared.
  wire [3:0] n6_pg;
  if (CMAC_ID==0) assign n6_pg[3:2] = 0;
  wire native_rst, path_reset, host_req, host_link;
  taxi_sync_reset #(.N(4)) nr (.clk(mac_clk),.rst(mac_reset||rx_reset||tx_reset),.out(native_rst));
  taxi_sync_reset #(.N(4)) pr (.clk(mac_clk),.rst(native_rst||!rx_status),.out(path_reset));
  xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
    req_sync (.src_arst(n6_host_enabled),.dest_clk(mac_clk),.dest_arst(host_req));
  xpm_cdc_single #(.DEST_SYNC_FF(3),.INIT_SYNC_FF(1),.SRC_INPUT_REG(0)) lnk_sync
    (.src_clk(1'b0),.src_in(n6_host_link),.dest_clk(mac_clk),.dest_out(host_link));
  wire test_block;
  xpm_cdc_single #(.DEST_SYNC_FF(3),.INIT_SYNC_FF(1),.SRC_INPUT_REG(0)) block_sync
    (.src_clk(1'b0),.src_in(n6_test_inhibit),.dest_clk(mac_clk),.dest_out(test_block));
  reg [23:0] ticks=0;
  always @(posedge mac_clk) ticks<=ticks+1'b1;
  assign n6_tick_o=ticks[6];
  assign n6_alive_o=ticks[23];
  assign n6_link_o=rx_status;
  wire [2:0] command;
  wire [32:0] sent, good, bad;
  wire [47:0] tx_cycles;
  wire [1:0] link_lost;
  assign n6_arm_o=command[1];
  // Never switch TX owners on a live packet. An arriving host lease
  // blocks new fabric frames immediately, and waits for the accepted tail
  // and all local FIFO entries to leave before acknowledging the lease.
  wire fabric_req;
  xpm_cdc_async_rst #(.DEST_SYNC_FF(5),.INIT_SYNC_FF(1),.RST_ACTIVE_HIGH(0)) fabric_sync
      (.src_arst(fabric_request),.dest_clk(mac_clk),.dest_arst(fabric_req));
  reg inhibit=1, test_on=0, host_on=0;
  reg fabric_on=0, fabric_depart=0, fabric_partial=0;
  reg [3:0] idle_guard=0;
  reg [2:0] fill=0;
  wire test_want=!inhibit && !host_link && !host_req && !test_block && command[1];
  wire fabric_want=fabric_req && !host_req && !test_want && rx_status;
  always @(posedge mac_clk) begin
      if (native_rst || host_link || host_req || test_block) inhibit<=1;
      else if (!command[1] && !command[0]) inhibit<=0;
      test_on<=!native_rst && !host_on && !fabric_on && test_want;
      host_on<=!native_rst && !test_on && !fabric_on && host_link && host_req;
      if(native_rst || host_on || test_on || fabric_on || !fabric_want || fill!=0)
          idle_guard<=0;
      else if(!(&idle_guard)) idle_guard<=idle_guard+1'b1;
      if(native_rst) begin
          fabric_on<=0;
          fabric_depart<=0;
      end else if(!fabric_on) begin
          fabric_on<=(&idle_guard) && fabric_want && !host_on && !test_on;
          fabric_depart<=0;
      end else if(!fabric_want || fabric_depart) begin
          fabric_depart<=1;
          if(!fabric_partial && fill==0) fabric_on<=0;
      end
  end
  assign fabric_live=fabric_on && !fabric_depart && fabric_want && !native_rst;
  assign n6_host_mac=host_on && !native_rst;
  taxi_axis_if #(.DATA_W(512),.USER_EN(1)) rx(),tx();
  assign rx.tdata=m_axis_rx_tdata;
  assign rx.tkeep=m_axis_rx_tkeep;
  assign rx.tlast=m_axis_rx_tlast;
  assign rx.tuser=m_axis_rx_tuser_err;
  assign rx.tvalid=rx_valid_mac && test_on;
  // After enabling the host only start on a new frame, never mid-packet.
  reg rx_partial=0, rx_admit=0;
  always @(posedge mac_clk) begin
      if(native_rst) rx_partial<=0;
      else if(rx_valid_mac) rx_partial<=!m_axis_rx_tlast;
      if(!host_on || native_rst) rx_admit<=0;
      else if(!rx_partial || (rx_valid_mac && m_axis_rx_tlast)) rx_admit<=1;
  end
  assign m_axis_rx_tvalid=rx_valid_mac && host_on && (rx_admit || !rx_partial) && !native_rst;

  // CMAC RX never stalls. The lease may have started between beats.
  reg fabric_admit=0;
  always @(posedge mac_clk) begin
      if(!fabric_live) fabric_admit<=0;
      else if(!rx_partial || (rx_valid_mac && m_axis_rx_tlast)) fabric_admit<=1;
  end
  assign fabric_rx_valid=rx_valid_mac && fabric_live && (fabric_admit || !rx_partial);
  assign fabric_rx_data=m_axis_rx_tdata;
  assign fabric_rx_keep=m_axis_rx_tkeep;
  assign fabric_rx_last=m_axis_rx_tlast;
  assign fabric_rx_err=m_axis_rx_tuser_err;

  // 4-entry FIFO at the CMAC. The local read pointer changes only on
  // consumption. CMAC backpressure no longer enables a wide input register.
  reg [1:0] rd=0, wr=0;
  (* ram_style="distributed" *) reg [577:0] data_q[0:3];
  wire tx_valid_mac=(fill!=0);
  wire can_push=!fill[2];
  assign tx.tready=test_on && can_push;
  assign s_axis_tx_tready=host_on && can_push;
  assign fabric_tx_ready=can_push && (fabric_live || fabric_partial) && !native_rst;
  // A hard fabric reset can abort a frame. Terminate a broken transfer
  // as an errored packet, never append a beat from the next owner.
  wire fabric_abort=fabric_partial && !fabric_tx_valid;
  wire fabric_push=fabric_tx_ready && (fabric_tx_valid || fabric_abort);
  always @(posedge mac_clk) begin
      if(native_rst || !fabric_on) fabric_partial<=0;
      else if(fabric_push) fabric_partial<=!fabric_tx_last && !fabric_abort;
  end
  wire push=fabric_push || (tx.tready && tx.tvalid) || (s_axis_tx_tvalid && s_axis_tx_tready);
  wire pop=tx_ready_mac && tx_valid_mac;
  wire [511:0] out_data;
  wire [63:0] out_keep;
  wire out_last,out_user;
  assign c4_mac_sent=pop && out_last && n6_host_mac;
  assign {out_last,out_user,out_keep,out_data}=data_q[rd];
  always @(posedge mac_clk) begin
      // wr points to an unowned slot whenever fill<4. Speculatively
      // write that slot, but only push may commit it. At fill==4 the head
      // aliases wr, so even a simultaneous pop must inhibit the write.
      if (can_push) data_q[wr]<=host_on ?
           {s_axis_tx_tlast,s_axis_tx_tuser_err,s_axis_tx_tkeep,s_axis_tx_tdata} :
           test_on ? {tx.tlast,tx.tuser,tx.tkeep,tx.tdata} :
           {fabric_tx_last || fabric_abort,fabric_abort,fabric_tx_keep,fabric_tx_data};
      if (native_rst || (!test_on && !host_on && !fabric_on)) begin rd<=0; wr<=0; fill<=0; end
      else begin
          if (push) wr<=wr+1'b1;
          if (pop) rd<=rd+1'b1;
          if (push!=pop) fill<=push ? fill+1'b1 : fill-1'b1;
      end
  end
  for(genvar p=CMAC_ID;p<CMAC_ID+1;p++) begin: port_test
      sn1000_vio_optical test_vio (
          .clk(mac_clk), .probe_out0(command),
          .probe_in0({30'd0, link_lost}), .probe_in1({tx_cycles,bad,good,sent})
      );
      sn1000_optical_test #(.PORT(p!=0)) test_path (
          .clk(mac_clk),.rst(native_rst || host_req || host_link || test_block),
          .tx_fault(tx_overflow||tx_underflow),.link_ready(!path_reset && aligned),
          .local_test(command[2]),.start_tx(command[0] && test_on),.arm_rx(test_on),
          .rx(rx),.tx(tx),.tx_cycles(tx_cycles),.sent(sent),.good(good),.bad(bad),
          .tx_link_lost(link_lost[0]),.rx_link_lost(link_lost[1])
      );
  end
  for(genvar p=CMAC_ID;p<CMAC_ID+1;p++) begin: port_debug
      reg [31:0] correct=0, uncorrect=0, good_count=0, bad_count=0;
      reg [47:0] lane_sample=0;
      always @(posedge mac_clk) begin
          lane_sample<=lane_status;
          if(native_rst) begin correct<=0; uncorrect<=0; good_count<=0; bad_count<=0; end
          else begin
              correct<=correct+32'(fec_corrected);
              uncorrect<=uncorrect+32'(fec_uncorrected);
              good_count<=good_count+32'(rx_good);
              bad_count<=bad_count+32'(bad_fcs);
          end
      end
      wire [31:0] flags={16'h0,n6_pg,2'b00,tx_overflow,tx_underflow,
          fec_enable,path_reset,tx_reset,rx_reset,remote_fault,local_fault,hi_ber,aligned};
      wire [191:0] fec_data;
      fec_observer observer(.clk(mac_clk),.rst(native_rst),.inc(symbol_inc),
          .cw(cw_inc),.mapping(lane_map),.am(lane_status[43:40]),
          .aligned(lane_status[44]),.hi_ser(lane_status[45]),.data(fec_data));
      reg q_ok=0, q_rx=0, q_tx=0;
      always @(posedge mac_clk) begin
          q_ok<=rx_status && aligned && !hi_ber && !local_fault && !remote_fault &&
                !native_rst && (&lane_status[44:40]) && !lane_status[45];
          q_rx<=rx_reset;
          q_tx<=tx_reset;
      end
      assign s3_lock=q_ok;
      assign s3_rx=q_rx;
      assign s3_tx=q_tx;
      if (CMAC_ID==0) begin: s3_rx0
          s3_capture cap(.mac(mac_clk),.ctrl(clk125),.rst(mac_reset),.measure(s3_measure),
              .rx_rst(q_rx),.tx_rst(q_tx),.healthy(q_ok),
              .corr_inc(fec_corrected),.unc_inc(fec_uncorrected),.sym_inc(|symbol_inc),
              .corrected(correct),.uncorrected(uncorrect),.fec(fec_data),
              .sample(s3_data),.valid(s3_valid));
      end else begin: s3_no_capture
          assign s3_data=0;
          assign s3_valid=0;
      end
      sn1000_vio_status status_vio(.clk(mac_clk),.probe_in2(fec_data),
          .probe_in0({lane_sample,flags}),
          .probe_in1({bad_count,good_count,uncorrect,correct,sent[31:0],32'd0,bad[31:0],good[31:0]}));
  end

  n6_monitor #(.ID(CMAC_ID)) monitor (
      .aclk(axil_aclk), .aresetn(!cmac_sys_reset), .mac_clk(mac_clk), .mac_reset(mac_reset),
      .tx_packet(s_axis_tx_tvalid && s_axis_tx_tready && s_axis_tx_tlast),
      .rx_packet(m_axis_rx_tvalid && m_axis_rx_tlast),
      .am(lane_status[43:40]), .fec_aligned(lane_status[44]), .hi_ser(lane_status[45]),
      .awvalid(s_axil_awvalid), .awready(s_axil_awready), .wvalid(s_axil_wvalid),
      .wready(s_axil_wready), .bvalid(s_axil_bvalid), .bready(s_axil_bready), .bresp(s_axil_bresp),
      .araddr(s_axil_araddr), .arvalid(s_axil_arvalid), .arready(s_axil_arready),
      .rvalid(s_axil_rvalid), .rready(s_axil_rready), .rresp(s_axil_rresp), .rdata(s_axil_rdata),
      .*
  );

  generate if (CMAC_ID == 0) begin
    cmac_usplus_0 cmac_inst (
        .gt0_rxp_in(gt_rxp[0]),
        .gt0_rxn_in(gt_rxn[0]),
        .gt1_rxp_in(gt_rxp[1]),
        .gt1_rxn_in(gt_rxn[1]),
        .gt2_rxp_in(gt_rxp[2]),
        .gt2_rxn_in(gt_rxn[2]),
        .gt3_rxp_in(gt_rxp[3]),
        .gt3_rxn_in(gt_rxn[3]),
        .gt0_txp_out(gt_txp[0]),
        .gt0_txn_out(gt_txn[0]),
        .gt1_txp_out(gt_txp[1]),
        .gt1_txn_out(gt_txn[1]),
        .gt2_txp_out(gt_txp[2]),
        .gt2_txn_out(gt_txn[2]),
        .gt3_txp_out(gt_txp[3]),
        .gt3_txn_out(gt_txn[3]),
        .temperature(temperature),
        .gt_txusrclk2(mac_clk),
        .gt_loopback_in({4{1'b0,near_loop}}),
        .gt_eyescanreset('0),
        .gt_rxcdrhold('0),
        .gt_rxpolarity('0),
        .gt_txpolarity('0),
        .gt_txinhibit('0),
        .gt_ref_clk_out(),
        .gt_rxrecclkout(),
        .gt_powergoodout(n6_pg[1:0]),
        .gt_txbufstatus(),
        .gt_rxprbscntreset('0),
        .gt_rxprbserr(), .gt_rxresetdone(), .gt_txresetdone(),
        .gt_rxbufstatus(),
        .gtwiz_reset_tx_datapath('0),
        .gtwiz_reset_rx_datapath(rx_restart),
        .gt_drpclk(clk125),
        .gt_drpdo(),
        .gt_drprdy(),
        .gt_drpen('0),
        .gt_drpwe('0),
        .gt_drpaddr('0),
        .gt_drpdi('0),
        .ctl_tx_rsfec_enable(fec_enable),
        .ctl_rx_rsfec_enable(fec_enable),
        .ctl_rsfec_ieee_error_indication_mode('0),
        .ctl_rx_rsfec_enable_correction(1'b1),
        .ctl_rx_rsfec_enable_indication(1'b1),
        .stat_rx_rsfec_am_lock0(lane_status[40]),
        .stat_rx_rsfec_am_lock1(lane_status[41]),
        .stat_rx_rsfec_am_lock2(lane_status[42]),
        .stat_rx_rsfec_am_lock3(lane_status[43]),
        .stat_rx_rsfec_corrected_cw_inc(fec_corrected),
        .stat_rx_rsfec_cw_inc(cw_inc),
        .stat_rx_rsfec_err_count0_inc(symbol_inc[2:0]),
        .stat_rx_rsfec_err_count1_inc(symbol_inc[5:3]),
        .stat_rx_rsfec_err_count2_inc(symbol_inc[8:6]),
        .stat_rx_rsfec_err_count3_inc(symbol_inc[11:9]),
        .stat_rx_rsfec_hi_ser(lane_status[45]),
        .stat_rx_rsfec_lane_alignment_status(lane_status[44]),
        .stat_rx_rsfec_lane_fill_0(),
        .stat_rx_rsfec_lane_fill_1(),
        .stat_rx_rsfec_lane_fill_2(),
        .stat_rx_rsfec_lane_fill_3(),
        .stat_rx_rsfec_lane_mapping(lane_map),
        .stat_rx_rsfec_uncorrected_cw_inc(fec_uncorrected),
        .sys_reset(sys_reset),
        .dual0_gt_ref_clk_p(dual0_gt_ref_clk_p),
        .dual0_gt_ref_clk_n(dual0_gt_ref_clk_n),
        .dual1_gt_ref_clk_p(dual1_gt_ref_clk_p),
        .dual1_gt_ref_clk_n(dual1_gt_ref_clk_n),
        .init_clk(clk125),
        .rx_axis_tvalid(rx_valid_mac),
        .rx_axis_tdata(m_axis_rx_tdata),
        .rx_axis_tlast(m_axis_rx_tlast),
        .rx_axis_tkeep(m_axis_rx_tkeep),
        .rx_axis_tuser(m_axis_rx_tuser_err),
        .rx_otn_bip8_0(),
        .rx_otn_bip8_1(),
        .rx_otn_bip8_2(),
        .rx_otn_bip8_3(),
        .rx_otn_bip8_4(),
        .rx_otn_data_0(),
        .rx_otn_data_1(),
        .rx_otn_data_2(),
        .rx_otn_data_3(),
        .rx_otn_data_4(),
        .rx_otn_ena(),
        .rx_otn_lane0(),
        .rx_otn_vlmarker(),
        .rx_preambleout(),
        .usr_rx_reset(rx_reset),
        .gt_rxusrclk2(),
        .stat_rx_aligned(aligned),
        .stat_rx_aligned_err(),
        .stat_rx_bad_code(),
        .stat_rx_bad_fcs(bad_fcs),
        .stat_rx_bad_preamble(),
        .stat_rx_bad_sfd(),
        .stat_rx_bip_err_0(),
        .stat_rx_bip_err_1(),
        .stat_rx_bip_err_10(),
        .stat_rx_bip_err_11(),
        .stat_rx_bip_err_12(),
        .stat_rx_bip_err_13(),
        .stat_rx_bip_err_14(),
        .stat_rx_bip_err_15(),
        .stat_rx_bip_err_16(),
        .stat_rx_bip_err_17(),
        .stat_rx_bip_err_18(),
        .stat_rx_bip_err_19(),
        .stat_rx_bip_err_2(),
        .stat_rx_bip_err_3(),
        .stat_rx_bip_err_4(),
        .stat_rx_bip_err_5(),
        .stat_rx_bip_err_6(),
        .stat_rx_bip_err_7(),
        .stat_rx_bip_err_8(),
        .stat_rx_bip_err_9(),
        .stat_rx_block_lock(lane_status[19:0]),
        .stat_rx_broadcast(),
        .stat_rx_fragment(),
        .stat_rx_framing_err_0(),
        .stat_rx_framing_err_1(),
        .stat_rx_framing_err_10(),
        .stat_rx_framing_err_11(),
        .stat_rx_framing_err_12(),
        .stat_rx_framing_err_13(),
        .stat_rx_framing_err_14(),
        .stat_rx_framing_err_15(),
        .stat_rx_framing_err_16(),
        .stat_rx_framing_err_17(),
        .stat_rx_framing_err_18(),
        .stat_rx_framing_err_19(),
        .stat_rx_framing_err_2(),
        .stat_rx_framing_err_3(),
        .stat_rx_framing_err_4(),
        .stat_rx_framing_err_5(),
        .stat_rx_framing_err_6(),
        .stat_rx_framing_err_7(),
        .stat_rx_framing_err_8(),
        .stat_rx_framing_err_9(),
        .stat_rx_framing_err_valid_0(),
        .stat_rx_framing_err_valid_1(),
        .stat_rx_framing_err_valid_10(),
        .stat_rx_framing_err_valid_11(),
        .stat_rx_framing_err_valid_12(),
        .stat_rx_framing_err_valid_13(),
        .stat_rx_framing_err_valid_14(),
        .stat_rx_framing_err_valid_15(),
        .stat_rx_framing_err_valid_16(),
        .stat_rx_framing_err_valid_17(),
        .stat_rx_framing_err_valid_18(),
        .stat_rx_framing_err_valid_19(),
        .stat_rx_framing_err_valid_2(),
        .stat_rx_framing_err_valid_3(),
        .stat_rx_framing_err_valid_4(),
        .stat_rx_framing_err_valid_5(),
        .stat_rx_framing_err_valid_6(),
        .stat_rx_framing_err_valid_7(),
        .stat_rx_framing_err_valid_8(),
        .stat_rx_framing_err_valid_9(),
        .stat_rx_got_signal_os(),
        .stat_rx_hi_ber(hi_ber),
        .stat_rx_inrangeerr(),
        .stat_rx_internal_local_fault(lane_status[46]),
        .stat_rx_jabber(),
        .stat_rx_local_fault(local_fault),
        .stat_rx_mf_err(),
        .stat_rx_mf_len_err(),
        .stat_rx_mf_repeat_err(),
        .stat_rx_misaligned(),
        .stat_rx_multicast(),
        .stat_rx_oversize(),
        .stat_rx_packet_1024_1518_bytes(),
        .stat_rx_packet_128_255_bytes(),
        .stat_rx_packet_1519_1522_bytes(),
        .stat_rx_packet_1523_1548_bytes(),
        .stat_rx_packet_1549_2047_bytes(),
        .stat_rx_packet_2048_4095_bytes(),
        .stat_rx_packet_256_511_bytes(),
        .stat_rx_packet_4096_8191_bytes(),
        .stat_rx_packet_512_1023_bytes(),
        .stat_rx_packet_64_bytes(),
        .stat_rx_packet_65_127_bytes(),
        .stat_rx_packet_8192_9215_bytes(),
        .stat_rx_packet_bad_fcs(),
        .stat_rx_packet_large(),
        .stat_rx_packet_small(),
        .ctl_rx_enable(1'b1),
        .ctl_rx_force_resync('0),
        .ctl_rx_test_pattern('0),
        .core_rx_reset('0),
        .rx_clk(mac_clk),
        .stat_rx_received_local_fault(lane_status[47]),
        .stat_rx_remote_fault(remote_fault),
        .stat_rx_status(rx_status),
        .stat_rx_stomped_fcs(),
        .stat_rx_synced(lane_status[39:20]),
        .stat_rx_synced_err(),
        .stat_rx_test_pattern_mismatch(),
        .stat_rx_toolong(),
        .stat_rx_total_bytes(),
        .stat_rx_total_good_bytes(),
        .stat_rx_total_good_packets(rx_good),
        .stat_rx_total_packets(),
        .stat_rx_truncated(),
        .stat_rx_undersize(),
        .stat_rx_unicast(),
        .stat_rx_vlan(),
        .stat_rx_pcsl_demuxed(),
        .stat_rx_pcsl_number_0(),
        .stat_rx_pcsl_number_1(),
        .stat_rx_pcsl_number_10(),
        .stat_rx_pcsl_number_11(),
        .stat_rx_pcsl_number_12(),
        .stat_rx_pcsl_number_13(),
        .stat_rx_pcsl_number_14(),
        .stat_rx_pcsl_number_15(),
        .stat_rx_pcsl_number_16(),
        .stat_rx_pcsl_number_17(),
        .stat_rx_pcsl_number_18(),
        .stat_rx_pcsl_number_19(),
        .stat_rx_pcsl_number_2(),
        .stat_rx_pcsl_number_3(),
        .stat_rx_pcsl_number_4(),
        .stat_rx_pcsl_number_5(),
        .stat_rx_pcsl_number_6(),
        .stat_rx_pcsl_number_7(),
        .stat_rx_pcsl_number_8(),
        .stat_rx_pcsl_number_9(),
        .stat_tx_bad_fcs(),
        .stat_tx_broadcast(),
        .stat_tx_frame_error(),
        .stat_tx_local_fault(),
        .stat_tx_multicast(),
        .stat_tx_packet_1024_1518_bytes(),
        .stat_tx_packet_128_255_bytes(),
        .stat_tx_packet_1519_1522_bytes(),
        .stat_tx_packet_1523_1548_bytes(),
        .stat_tx_packet_1549_2047_bytes(),
        .stat_tx_packet_2048_4095_bytes(),
        .stat_tx_packet_256_511_bytes(),
        .stat_tx_packet_4096_8191_bytes(),
        .stat_tx_packet_512_1023_bytes(),
        .stat_tx_packet_64_bytes(),
        .stat_tx_packet_65_127_bytes(),
        .stat_tx_packet_8192_9215_bytes(),
        .stat_tx_packet_large(),
        .stat_tx_packet_small(),
        .stat_tx_total_bytes(),
        .stat_tx_total_good_bytes(),
        .stat_tx_total_good_packets(),
        .stat_tx_total_packets(),
        .stat_tx_unicast(),
        .stat_tx_vlan(),
        .ctl_tx_enable(1'b1),
        .ctl_tx_send_idle('0),
        .ctl_tx_send_rfi(!aligned),
        .ctl_tx_send_lfi('0),
        .ctl_tx_test_pattern('0),
        .core_tx_reset('0),
        .tx_axis_tready(tx_ready_mac),
        .tx_axis_tvalid(tx_valid_mac),
        .tx_axis_tdata(out_data),
        .tx_axis_tlast(out_last),
        .tx_axis_tkeep(out_keep),
        .tx_axis_tuser(out_user),
        .tx_ovfout(tx_overflow),
        .tx_unfout(tx_underflow),
        .tx_preamblein('0),
        .usr_tx_reset(tx_reset),
        .core_drp_reset(sys_reset),
        .drp_clk(clk125),
        .drp_addr('0),
        .drp_di('0),
        .drp_en('0),
        .drp_do(),
        .drp_rdy(),
        .drp_we('0)
    );
  end else begin
    cmac_usplus_1 cmac_inst (
        .gt_txp_out(gt_txp),
        .gt_txn_out(gt_txn),
        .gt_rxp_in(gt_rxp),
        .gt_rxn_in(gt_rxn),
        .gt_txusrclk2(mac_clk),
        .gt_loopback_in({4{1'b0,near_loop}}),
        .gt_ref_clk_out(),
        .gt_rxrecclkout(),
        .gt_powergoodout(n6_pg),
        .gtwiz_reset_tx_datapath('0),
        .gtwiz_reset_rx_datapath(rx_restart),
        .ctl_tx_rsfec_enable(fec_enable),
        .ctl_rx_rsfec_enable(fec_enable),
        .ctl_rsfec_ieee_error_indication_mode('0),
        .ctl_rx_rsfec_enable_correction(1'b1),
        .ctl_rx_rsfec_enable_indication(1'b1),
        .stat_rx_rsfec_am_lock0(lane_status[40]),
        .stat_rx_rsfec_am_lock1(lane_status[41]),
        .stat_rx_rsfec_am_lock2(lane_status[42]),
        .stat_rx_rsfec_am_lock3(lane_status[43]),
        .stat_rx_rsfec_corrected_cw_inc(fec_corrected),
        .stat_rx_rsfec_cw_inc(cw_inc),
        .stat_rx_rsfec_err_count0_inc(symbol_inc[2:0]),
        .stat_rx_rsfec_err_count1_inc(symbol_inc[5:3]),
        .stat_rx_rsfec_err_count2_inc(symbol_inc[8:6]),
        .stat_rx_rsfec_err_count3_inc(symbol_inc[11:9]),
        .stat_rx_rsfec_hi_ser(lane_status[45]),
        .stat_rx_rsfec_lane_alignment_status(lane_status[44]),
        .stat_rx_rsfec_lane_fill_0(),
        .stat_rx_rsfec_lane_fill_1(),
        .stat_rx_rsfec_lane_fill_2(),
        .stat_rx_rsfec_lane_fill_3(),
        .stat_rx_rsfec_lane_mapping(lane_map),
        .stat_rx_rsfec_uncorrected_cw_inc(fec_uncorrected),
        .sys_reset(sys_reset),
        .gt_ref_clk_p(gt_refclk_p),
        .gt_ref_clk_n(gt_refclk_n),
        .init_clk(clk125),
        .rx_axis_tvalid(rx_valid_mac),
        .rx_axis_tdata(m_axis_rx_tdata),
        .rx_axis_tlast(m_axis_rx_tlast),
        .rx_axis_tkeep(m_axis_rx_tkeep),
        .rx_axis_tuser(m_axis_rx_tuser_err),
        .rx_otn_bip8_0(),
        .rx_otn_bip8_1(),
        .rx_otn_bip8_2(),
        .rx_otn_bip8_3(),
        .rx_otn_bip8_4(),
        .rx_otn_data_0(),
        .rx_otn_data_1(),
        .rx_otn_data_2(),
        .rx_otn_data_3(),
        .rx_otn_data_4(),
        .rx_otn_ena(),
        .rx_otn_lane0(),
        .rx_otn_vlmarker(),
        .rx_preambleout(),
        .usr_rx_reset(rx_reset),
        .gt_rxusrclk2(),
        .stat_rx_aligned(aligned),
        .stat_rx_aligned_err(),
        .stat_rx_bad_code(),
        .stat_rx_bad_fcs(bad_fcs),
        .stat_rx_bad_preamble(),
        .stat_rx_bad_sfd(),
        .stat_rx_bip_err_0(),
        .stat_rx_bip_err_1(),
        .stat_rx_bip_err_10(),
        .stat_rx_bip_err_11(),
        .stat_rx_bip_err_12(),
        .stat_rx_bip_err_13(),
        .stat_rx_bip_err_14(),
        .stat_rx_bip_err_15(),
        .stat_rx_bip_err_16(),
        .stat_rx_bip_err_17(),
        .stat_rx_bip_err_18(),
        .stat_rx_bip_err_19(),
        .stat_rx_bip_err_2(),
        .stat_rx_bip_err_3(),
        .stat_rx_bip_err_4(),
        .stat_rx_bip_err_5(),
        .stat_rx_bip_err_6(),
        .stat_rx_bip_err_7(),
        .stat_rx_bip_err_8(),
        .stat_rx_bip_err_9(),
        .stat_rx_block_lock(lane_status[19:0]),
        .stat_rx_broadcast(),
        .stat_rx_fragment(),
        .stat_rx_framing_err_0(),
        .stat_rx_framing_err_1(),
        .stat_rx_framing_err_10(),
        .stat_rx_framing_err_11(),
        .stat_rx_framing_err_12(),
        .stat_rx_framing_err_13(),
        .stat_rx_framing_err_14(),
        .stat_rx_framing_err_15(),
        .stat_rx_framing_err_16(),
        .stat_rx_framing_err_17(),
        .stat_rx_framing_err_18(),
        .stat_rx_framing_err_19(),
        .stat_rx_framing_err_2(),
        .stat_rx_framing_err_3(),
        .stat_rx_framing_err_4(),
        .stat_rx_framing_err_5(),
        .stat_rx_framing_err_6(),
        .stat_rx_framing_err_7(),
        .stat_rx_framing_err_8(),
        .stat_rx_framing_err_9(),
        .stat_rx_framing_err_valid_0(),
        .stat_rx_framing_err_valid_1(),
        .stat_rx_framing_err_valid_10(),
        .stat_rx_framing_err_valid_11(),
        .stat_rx_framing_err_valid_12(),
        .stat_rx_framing_err_valid_13(),
        .stat_rx_framing_err_valid_14(),
        .stat_rx_framing_err_valid_15(),
        .stat_rx_framing_err_valid_16(),
        .stat_rx_framing_err_valid_17(),
        .stat_rx_framing_err_valid_18(),
        .stat_rx_framing_err_valid_19(),
        .stat_rx_framing_err_valid_2(),
        .stat_rx_framing_err_valid_3(),
        .stat_rx_framing_err_valid_4(),
        .stat_rx_framing_err_valid_5(),
        .stat_rx_framing_err_valid_6(),
        .stat_rx_framing_err_valid_7(),
        .stat_rx_framing_err_valid_8(),
        .stat_rx_framing_err_valid_9(),
        .stat_rx_got_signal_os(),
        .stat_rx_hi_ber(hi_ber),
        .stat_rx_inrangeerr(),
        .stat_rx_internal_local_fault(lane_status[46]),
        .stat_rx_jabber(),
        .stat_rx_local_fault(local_fault),
        .stat_rx_mf_err(),
        .stat_rx_mf_len_err(),
        .stat_rx_mf_repeat_err(),
        .stat_rx_misaligned(),
        .stat_rx_multicast(),
        .stat_rx_oversize(),
        .stat_rx_packet_1024_1518_bytes(),
        .stat_rx_packet_128_255_bytes(),
        .stat_rx_packet_1519_1522_bytes(),
        .stat_rx_packet_1523_1548_bytes(),
        .stat_rx_packet_1549_2047_bytes(),
        .stat_rx_packet_2048_4095_bytes(),
        .stat_rx_packet_256_511_bytes(),
        .stat_rx_packet_4096_8191_bytes(),
        .stat_rx_packet_512_1023_bytes(),
        .stat_rx_packet_64_bytes(),
        .stat_rx_packet_65_127_bytes(),
        .stat_rx_packet_8192_9215_bytes(),
        .stat_rx_packet_bad_fcs(),
        .stat_rx_packet_large(),
        .stat_rx_packet_small(),
        .ctl_rx_enable(1'b1),
        .ctl_rx_force_resync('0),
        .ctl_rx_test_pattern('0),
        .core_rx_reset('0),
        .rx_clk(mac_clk),
        .stat_rx_received_local_fault(lane_status[47]),
        .stat_rx_remote_fault(remote_fault),
        .stat_rx_status(rx_status),
        .stat_rx_stomped_fcs(),
        .stat_rx_synced(lane_status[39:20]),
        .stat_rx_synced_err(),
        .stat_rx_test_pattern_mismatch(),
        .stat_rx_toolong(),
        .stat_rx_total_bytes(),
        .stat_rx_total_good_bytes(),
        .stat_rx_total_good_packets(rx_good),
        .stat_rx_total_packets(),
        .stat_rx_truncated(),
        .stat_rx_undersize(),
        .stat_rx_unicast(),
        .stat_rx_vlan(),
        .stat_rx_pcsl_demuxed(),
        .stat_rx_pcsl_number_0(),
        .stat_rx_pcsl_number_1(),
        .stat_rx_pcsl_number_10(),
        .stat_rx_pcsl_number_11(),
        .stat_rx_pcsl_number_12(),
        .stat_rx_pcsl_number_13(),
        .stat_rx_pcsl_number_14(),
        .stat_rx_pcsl_number_15(),
        .stat_rx_pcsl_number_16(),
        .stat_rx_pcsl_number_17(),
        .stat_rx_pcsl_number_18(),
        .stat_rx_pcsl_number_19(),
        .stat_rx_pcsl_number_2(),
        .stat_rx_pcsl_number_3(),
        .stat_rx_pcsl_number_4(),
        .stat_rx_pcsl_number_5(),
        .stat_rx_pcsl_number_6(),
        .stat_rx_pcsl_number_7(),
        .stat_rx_pcsl_number_8(),
        .stat_rx_pcsl_number_9(),
        .stat_tx_bad_fcs(),
        .stat_tx_broadcast(),
        .stat_tx_frame_error(),
        .stat_tx_local_fault(),
        .stat_tx_multicast(),
        .stat_tx_packet_1024_1518_bytes(),
        .stat_tx_packet_128_255_bytes(),
        .stat_tx_packet_1519_1522_bytes(),
        .stat_tx_packet_1523_1548_bytes(),
        .stat_tx_packet_1549_2047_bytes(),
        .stat_tx_packet_2048_4095_bytes(),
        .stat_tx_packet_256_511_bytes(),
        .stat_tx_packet_4096_8191_bytes(),
        .stat_tx_packet_512_1023_bytes(),
        .stat_tx_packet_64_bytes(),
        .stat_tx_packet_65_127_bytes(),
        .stat_tx_packet_8192_9215_bytes(),
        .stat_tx_packet_large(),
        .stat_tx_packet_small(),
        .stat_tx_total_bytes(),
        .stat_tx_total_good_bytes(),
        .stat_tx_total_good_packets(),
        .stat_tx_total_packets(),
        .stat_tx_unicast(),
        .stat_tx_vlan(),
        .ctl_tx_enable(1'b1),
        .ctl_tx_send_idle('0),
        .ctl_tx_send_rfi(!aligned),
        .ctl_tx_send_lfi('0),
        .ctl_tx_test_pattern('0),
        .core_tx_reset('0),
        .tx_axis_tready(tx_ready_mac),
        .tx_axis_tvalid(tx_valid_mac),
        .tx_axis_tdata(out_data),
        .tx_axis_tlast(out_last),
        .tx_axis_tkeep(out_keep),
        .tx_axis_tuser(out_user),
        .tx_ovfout(tx_overflow),
        .tx_unfout(tx_underflow),
        .tx_preamblein('0),
        .usr_tx_reset(tx_reset),
        .core_drp_reset(sys_reset),
        .drp_clk(clk125),
        .drp_addr('0),
        .drp_di('0),
        .drp_en('0),
        .drp_do(),
        .drp_rdy(),
        .drp_we('0)
    );
  end endgenerate
endmodule

// D8S3 snapshots run on TXUSRCLK2 even during a GT RX restart.
// The capture handshake is independent of the resettable live counters.
`timescale 1ns/1ps
`default_nettype none
module s3_capture(
    input wire mac, ctrl, rst, measure,
    input wire rx_rst, tx_rst, healthy,
    input wire corr_inc, unc_inc, sym_inc,
    input wire [31:0] corrected, uncorrected,
    input wire [191:0] fec,
    output wire [255:0] sample,
    output wire valid
);
    wire active, ack;
    xpm_cdc_single #(.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),.SRC_INPUT_REG(0))
        window_cdc(.src_clk(1'b0),.src_in(measure),.dest_clk(mac),.dest_out(active));
    reg prev=0, submit=0, send=0;
    reg [7:0] first_map=0, sticky=0;
    reg [255:0] data=0;
    // Pipeline the monitor taps, never feed data back to CMAC logic.
    reg [223:0] reading=0;
    reg [1:0] c_q=0, u_q=0;
    reg [2:0] s_q=0;
    reg [7:0] mapping=0;
    reg ok=0, rx=0, tx=0;
    always @(posedge mac) begin
        reading<={fec[159:0],uncorrected,corrected};
        // fec_observer registers symbol increments one extra clock.
        c_q<={c_q[0],corr_inc};
        u_q<={u_q[0],unc_inc};
        s_q<={s_q[1:0],sym_inc};
        mapping<=fec[167:160];
        ok<=healthy; rx<=rx_rst; tx<=tx_rst;
    end
    wire [7:0] events_now={!ok,rx,tx,mapping!=first_map,
        s_q[2],c_q[1],u_q[1],1'b0};
    // OR changes over every MAC cycle, including the final sampled edge.
    // These flags also detect exact 32-bit wraps in a window.
    always @(posedge mac) begin
        prev<=active;
        submit<=0;
        if (ack) send<=0;
        else if (submit) send<=1;
        if (rst) begin
            prev<=0; sticky<=0;
        end else if (active && !prev) begin
            first_map<=mapping;
            sticky<=0;
            data<={8'h53,8'b0,4'b0,1'b1,rx,tx,ok,mapping,reading};
            submit<=1;
        end else if (prev) begin
            sticky<=sticky | events_now;
            if (!active) begin
                data<={8'h53,sticky | events_now,4'b0,1'b0,rx,tx,ok,mapping,reading};
                submit<=1;
            end
        end
    end
    // Internal acknowledgement gives precisely one dest_req per capture.
    xpm_cdc_handshake #(.WIDTH(256),.DEST_EXT_HSK(0),.DEST_SYNC_FF(4),
       .SRC_SYNC_FF(4),.INIT_SYNC_FF(1),.SIM_ASSERT_CHK(1)) packet (
        .src_clk(mac),.src_in(data),.src_send(send),.src_rcv(ack),
        .dest_clk(ctrl),.dest_req(valid),.dest_out(sample),.dest_ack(1'b0));
endmodule
`default_nettype wire
