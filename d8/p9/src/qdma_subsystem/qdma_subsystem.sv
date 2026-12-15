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
`include "open_nic_shell_macros.vh"
`timescale 1ns/1ps
module qdma_subsystem #(
  parameter int QDMA_ID       = 0,
  parameter int MIN_PKT_LEN   = 64,
  parameter int MAX_PKT_LEN   = 1518,
  parameter int USE_PHYS_FUNC = 1,
  parameter int NUM_PHYS_FUNC = 1,
  parameter int NUM_QUEUE     = 512
) (
  input                          s_axil_awvalid,
  input                   [31:0] s_axil_awaddr,
  output                         s_axil_awready,
  input                          s_axil_wvalid,
  input                   [31:0] s_axil_wdata,
  output                         s_axil_wready,
  output                         s_axil_bvalid,
  output                   [1:0] s_axil_bresp,
  input                          s_axil_bready,
  input                          s_axil_arvalid,
  input                   [31:0] s_axil_araddr,
  output                         s_axil_arready,
  output                         s_axil_rvalid,
  output                  [31:0] s_axil_rdata,
  output                   [1:0] s_axil_rresp,
  input                          s_axil_rready,

  output     [NUM_PHYS_FUNC-1:0] m_axis_h2c_tvalid,
  output [512*NUM_PHYS_FUNC-1:0] m_axis_h2c_tdata,
  output  [64*NUM_PHYS_FUNC-1:0] m_axis_h2c_tkeep,
  output     [NUM_PHYS_FUNC-1:0] m_axis_h2c_tlast,
  output  [16*NUM_PHYS_FUNC-1:0] m_axis_h2c_tuser_size,
  output  [16*NUM_PHYS_FUNC-1:0] m_axis_h2c_tuser_src,
  output  [16*NUM_PHYS_FUNC-1:0] m_axis_h2c_tuser_dst,
  input      [NUM_PHYS_FUNC-1:0] m_axis_h2c_tready,

  input      [NUM_PHYS_FUNC-1:0] s_axis_c2h_tvalid,
  input  [512*NUM_PHYS_FUNC-1:0] s_axis_c2h_tdata,
  input   [64*NUM_PHYS_FUNC-1:0] s_axis_c2h_tkeep,
  input      [NUM_PHYS_FUNC-1:0] s_axis_c2h_tlast,
  input   [16*NUM_PHYS_FUNC-1:0] s_axis_c2h_tuser_size,
  input   [16*NUM_PHYS_FUNC-1:0] s_axis_c2h_tuser_src,
  input   [16*NUM_PHYS_FUNC-1:0] s_axis_c2h_tuser_dst,
  output     [NUM_PHYS_FUNC-1:0] s_axis_c2h_tready,

`ifdef __synthesis__
  input                   [15:0] pcie_rxp,
  input                   [15:0] pcie_rxn,
  output                  [15:0] pcie_txp,
  output                  [15:0] pcie_txn,

  // BAR2-mapped master AXI-Lite feeding into system configuration block
  output                         m_axil_pcie_awvalid,
  output                  [31:0] m_axil_pcie_awaddr,
  input                          m_axil_pcie_awready,
  output                         m_axil_pcie_wvalid,
  output                  [31:0] m_axil_pcie_wdata,
  input                          m_axil_pcie_wready,
  input                          m_axil_pcie_bvalid,
  input                    [1:0] m_axil_pcie_bresp,
  output                         m_axil_pcie_bready,
  output                         m_axil_pcie_arvalid,
  output                  [31:0] m_axil_pcie_araddr,
  input                          m_axil_pcie_arready,
  input                          m_axil_pcie_rvalid,
  input                   [31:0] m_axil_pcie_rdata,
  input                    [1:0] m_axil_pcie_rresp,
  output                         m_axil_pcie_rready,

  input                          pcie_refclk_p,
  input                          pcie_refclk_n,
  input                          pcie_rstn,
  output                         user_lnk_up,
  output                         phy_ready,

  // This reset signal serves as a power-up reset for the entire system.  It is
  // routed into the `system_config` submodule to generate proper reset signals
  // for each submodule.
  output                         powerup_rstn,
`else // !`ifdef __synthesis__
  input                          s_axis_qdma_h2c_tvalid,
  input                  [511:0] s_axis_qdma_h2c_tdata,
  input                   [31:0] s_axis_qdma_h2c_tcrc,
  input                          s_axis_qdma_h2c_tlast,
  input                   [10:0] s_axis_qdma_h2c_tuser_qid,
  input                    [2:0] s_axis_qdma_h2c_tuser_port_id,
  input                          s_axis_qdma_h2c_tuser_err,
  input                   [31:0] s_axis_qdma_h2c_tuser_mdata,
  input                    [5:0] s_axis_qdma_h2c_tuser_mty,
  input                          s_axis_qdma_h2c_tuser_zero_byte,
  output                         s_axis_qdma_h2c_tready,

  output                         m_axis_qdma_c2h_tvalid,
  output                 [511:0] m_axis_qdma_c2h_tdata,
  output                  [31:0] m_axis_qdma_c2h_tcrc,
  output                         m_axis_qdma_c2h_tlast,
  output                         m_axis_qdma_c2h_ctrl_marker,
  output                   [2:0] m_axis_qdma_c2h_ctrl_port_id,
  output                   [6:0] m_axis_qdma_c2h_ctrl_ecc,
  output                  [15:0] m_axis_qdma_c2h_ctrl_len,
  output                  [10:0] m_axis_qdma_c2h_ctrl_qid,
  output                         m_axis_qdma_c2h_ctrl_has_cmpt,
  output                   [5:0] m_axis_qdma_c2h_mty,
  input                          m_axis_qdma_c2h_tready,

  output                         m_axis_qdma_cpl_tvalid,
  output                 [511:0] m_axis_qdma_cpl_tdata,
  output                   [1:0] m_axis_qdma_cpl_size,
  output                  [15:0] m_axis_qdma_cpl_dpar,
  output                  [10:0] m_axis_qdma_cpl_ctrl_qid,
  output                   [1:0] m_axis_qdma_cpl_ctrl_cmpt_type,
  output                  [15:0] m_axis_qdma_cpl_ctrl_wait_pld_pkt_id,
  output                   [2:0] m_axis_qdma_cpl_ctrl_port_id,
  output                         m_axis_qdma_cpl_ctrl_marker,
  output                         m_axis_qdma_cpl_ctrl_user_trig,
  output                   [2:0] m_axis_qdma_cpl_ctrl_col_idx,
  output                   [2:0] m_axis_qdma_cpl_ctrl_err_idx,
  output                         m_axis_qdma_cpl_ctrl_no_wrb_marker,
  input                          m_axis_qdma_cpl_tready,
`endif

  input                          mod_rstn,
  output                         mod_rst_done,

  input                          c4_test_active,
  input                          c4_path_ready, c4_path_empty,
  output                         c4_data_active,
`ifndef __synthesis__
  input                          c4_sim_rstn,
  input                          c4_sim_link,
`endif
  input                          axil_cfg_aresetn,
  input                          axil_cfg_aclk,

`ifdef __synthesis__
  output                         axil_aclk,

`ifdef __au55n__
  output                         ref_clk_100mhz,
`elsif __au55c__
  output                         ref_clk_100mhz,
`elsif __au50__
  output                         ref_clk_100mhz,
`elsif __au280__
  output                         ref_clk_100mhz,
`endif
  input                          axis_master_aclk,
  output                         axis_aclk

`else // !`ifdef __synthesis__
  output reg                     axil_aclk,

`ifdef __au55n__
  output reg                     ref_clk_100mhz,
`elsif __au55c__
  output reg                     ref_clk_100mhz,
`elsif __au50__
  output reg                     ref_clk_100mhz,
`elsif __au280__
  output reg                     ref_clk_100mhz,
`endif
  input reg                      axis_master_aclk,
  output reg                     axis_aclk

`endif
);

  wire         axis_qdma_h2c_tvalid;
  wire [511:0] axis_qdma_h2c_tdata;
  wire  [31:0] axis_qdma_h2c_tcrc;
  wire         axis_qdma_h2c_tlast;
  wire  [10:0] axis_qdma_h2c_tuser_qid;
  wire   [2:0] axis_qdma_h2c_tuser_port_id;
  wire         axis_qdma_h2c_tuser_err;
  wire  [31:0] axis_qdma_h2c_tuser_mdata;
  wire   [5:0] axis_qdma_h2c_tuser_mty;
  wire         axis_qdma_h2c_tuser_zero_byte;
  wire         axis_qdma_h2c_tready;

  wire         axis_qdma_c2h_tvalid;
  wire [511:0] axis_qdma_c2h_tdata;
  wire  [31:0] axis_qdma_c2h_tcrc;
  wire         axis_qdma_c2h_tlast;
  wire         axis_qdma_c2h_ctrl_marker;
  wire   [2:0] axis_qdma_c2h_ctrl_port_id;
  wire   [6:0] axis_qdma_c2h_ctrl_ecc;
  wire  [15:0] axis_qdma_c2h_ctrl_len;
  wire  [10:0] axis_qdma_c2h_ctrl_qid;
  wire         axis_qdma_c2h_ctrl_has_cmpt;
  wire   [5:0] axis_qdma_c2h_mty;
  wire         axis_qdma_c2h_tready;

  wire         axis_qdma_cpl_tvalid;
  wire [511:0] axis_qdma_cpl_tdata;
  wire   [1:0] axis_qdma_cpl_size;
  wire  [15:0] axis_qdma_cpl_dpar;
  wire  [10:0] axis_qdma_cpl_ctrl_qid;
  wire   [1:0] axis_qdma_cpl_ctrl_cmpt_type;
  wire  [15:0] axis_qdma_cpl_ctrl_wait_pld_pkt_id;
  wire   [2:0] axis_qdma_cpl_ctrl_port_id;
  wire         axis_qdma_cpl_ctrl_marker;
  wire         axis_qdma_cpl_ctrl_user_trig;
  wire   [2:0] axis_qdma_cpl_ctrl_col_idx;
  wire   [2:0] axis_qdma_cpl_ctrl_err_idx;
  wire         axis_qdma_cpl_ctrl_no_wrb_marker;
  wire         axis_qdma_cpl_tready;

  wire         h2c_byp_out_vld;
  wire [255:0] h2c_byp_out_dsc;
  wire         h2c_byp_out_st_mm;
  wire   [1:0] h2c_byp_out_dsc_sz;
  wire  [10:0] h2c_byp_out_qid;
  wire         h2c_byp_out_error;
  wire   [7:0] h2c_byp_out_func;
  wire  [15:0] h2c_byp_out_cidx;
  wire   [2:0] h2c_byp_out_port_id;
  wire   [3:0] h2c_byp_out_fmt;
  wire         h2c_byp_out_rdy;

  wire         h2c_byp_in_st_vld;
  wire  [63:0] h2c_byp_in_st_addr;
  wire  [15:0] h2c_byp_in_st_len;
  wire         h2c_byp_in_st_eop;
  wire         h2c_byp_in_st_sop;
  wire         h2c_byp_in_st_mrkr_req;
  wire   [2:0] h2c_byp_in_st_port_id;
  wire         h2c_byp_in_st_sdi;
  wire  [10:0] h2c_byp_in_st_qid;
  wire         h2c_byp_in_st_error;
  wire   [7:0] h2c_byp_in_st_func;
  wire  [15:0] h2c_byp_in_st_cidx;
  wire         h2c_byp_in_st_no_dma;
  wire         h2c_byp_in_st_rdy;

  wire         c2h_byp_out_vld;
  wire [255:0] c2h_byp_out_dsc;
  wire         c2h_byp_out_st_mm;
  wire  [10:0] c2h_byp_out_qid;
  wire   [1:0] c2h_byp_out_dsc_sz;
  wire         c2h_byp_out_error;
  wire   [7:0] c2h_byp_out_func;
  wire  [15:0] c2h_byp_out_cidx;
  wire   [2:0] c2h_byp_out_port_id;
  wire   [3:0] c2h_byp_out_fmt;
  wire   [6:0] c2h_byp_out_pfch_tag;
  wire         c2h_byp_out_rdy;

  wire         c2h_byp_in_st_csh_vld;
  wire  [63:0] c2h_byp_in_st_csh_addr;
  wire   [2:0] c2h_byp_in_st_csh_port_id;
  wire  [10:0] c2h_byp_in_st_csh_qid;
  wire         c2h_byp_in_st_csh_error;
  wire   [7:0] c2h_byp_in_st_csh_func;
  wire   [6:0] c2h_byp_in_st_csh_pfch_tag;
  wire         c2h_byp_in_st_csh_rdy;

  wire         axil_aresetn;
  wire         c4_axis_hw_rstn;
  wire         c4_link;
  wire         c4_port_rstn;
`ifdef __synthesis__
  assign c4_link = user_lnk_up;
  assign c4_port_rstn = pcie_rstn;
  // Arm may inspect BAR2, but all its BAR2 writes go to its own sink.
  wire [31:0] c4_pcie_awaddr;
  assign m_axil_pcie_awaddr = (QDMA_ID == 0) ? c4_pcie_awaddr : 32'h00014000;
`else
  assign c4_link = c4_sim_link;
  assign c4_port_rstn = c4_sim_rstn;
  assign c4_axis_hw_rstn = c4_sim_rstn;
`endif

  // Reset is clocked by the 125MHz AXI-Lite clock
  generic_reset #(
    .NUM_INPUT_CLK  (1),
    .RESET_DURATION (100)
  ) reset_inst (
    .mod_rstn     (mod_rstn),
    .mod_rst_done (mod_rst_done),
    .clk          (axil_aclk),
    .rstn         (axil_aresetn)
  );

`ifdef __synthesis__
  wire         pcie_refclk_gt;
  wire         pcie_refclk;

  IBUFDS_GTE4 pcie_refclk_buf (
    .CEB   (1'b0),
    .I     (pcie_refclk_p),
    .IB    (pcie_refclk_n),
    .O     (pcie_refclk_gt),
    .ODIV2 (pcie_refclk)
  );

  assign h2c_byp_out_rdy            = 1'b1;
  assign h2c_byp_in_st_vld          = 1'b0;
  assign h2c_byp_in_st_addr         = 0;
  assign h2c_byp_in_st_len          = 0;
  assign h2c_byp_in_st_eop          = 1'b0;
  assign h2c_byp_in_st_sop          = 1'b0;
  assign h2c_byp_in_st_mrkr_req     = 1'b0;
  assign h2c_byp_in_st_port_id      = 0;
  assign h2c_byp_in_st_sdi          = 1'b0;
  assign h2c_byp_in_st_qid          = 0;
  assign h2c_byp_in_st_error        = 1'b0;
  assign h2c_byp_in_st_func         = 0;
  assign h2c_byp_in_st_cidx         = 0;
  assign h2c_byp_in_st_no_dma       = 1'b0;

  assign c2h_byp_out_rdy            = 1'b1;
  assign c2h_byp_in_st_csh_vld      = 1'b0;
  assign c2h_byp_in_st_csh_addr     = 0;
  assign c2h_byp_in_st_csh_port_id  = 0;
  assign c2h_byp_in_st_csh_qid      = 0;
  assign c2h_byp_in_st_csh_error    = 1'b0;
  assign c2h_byp_in_st_csh_func     = 0;
  assign c2h_byp_in_st_csh_pfch_tag = 0;

  qdma_subsystem_qdma_wrapper #(
    .QDMA_ID (QDMA_ID)
  ) qdma_wrapper_inst (
    .pcie_rxp                        (pcie_rxp),
    .pcie_rxn                        (pcie_rxn),
    .pcie_txp                        (pcie_txp),
    .pcie_txn                        (pcie_txn),

    .m_axil_awvalid                  (m_axil_pcie_awvalid),
    .m_axil_awaddr                   (c4_pcie_awaddr),
    .m_axil_awready                  (m_axil_pcie_awready),
    .m_axil_wvalid                   (m_axil_pcie_wvalid),
    .m_axil_wdata                    (m_axil_pcie_wdata),
    .m_axil_wready                   (m_axil_pcie_wready),
    .m_axil_bvalid                   (m_axil_pcie_bvalid),
    .m_axil_bresp                    (m_axil_pcie_bresp),
    .m_axil_bready                   (m_axil_pcie_bready),
    .m_axil_arvalid                  (m_axil_pcie_arvalid),
    .m_axil_araddr                   (m_axil_pcie_araddr),
    .m_axil_arready                  (m_axil_pcie_arready),
    .m_axil_rvalid                   (m_axil_pcie_rvalid),
    .m_axil_rdata                    (m_axil_pcie_rdata),
    .m_axil_rresp                    (m_axil_pcie_rresp),
    .m_axil_rready                   (m_axil_pcie_rready),

    .m_axis_h2c_tvalid               (axis_qdma_h2c_tvalid),
    .m_axis_h2c_tdata                (axis_qdma_h2c_tdata),
    .m_axis_h2c_tcrc                 (axis_qdma_h2c_tcrc),
    .m_axis_h2c_tlast                (axis_qdma_h2c_tlast),
    .m_axis_h2c_tuser_qid            (axis_qdma_h2c_tuser_qid),
    .m_axis_h2c_tuser_port_id        (axis_qdma_h2c_tuser_port_id),
    .m_axis_h2c_tuser_err            (axis_qdma_h2c_tuser_err),
    .m_axis_h2c_tuser_mdata          (axis_qdma_h2c_tuser_mdata),
    .m_axis_h2c_tuser_mty            (axis_qdma_h2c_tuser_mty),
    .m_axis_h2c_tuser_zero_byte      (axis_qdma_h2c_tuser_zero_byte),
    .m_axis_h2c_tready               (axis_qdma_h2c_tready),

    .s_axis_c2h_tvalid               (axis_qdma_c2h_tvalid),
    .s_axis_c2h_tdata                (axis_qdma_c2h_tdata),
    .s_axis_c2h_tcrc                 (axis_qdma_c2h_tcrc),
    .s_axis_c2h_tlast                (axis_qdma_c2h_tlast),
    .s_axis_c2h_ctrl_marker          (axis_qdma_c2h_ctrl_marker),
    .s_axis_c2h_ctrl_port_id         (axis_qdma_c2h_ctrl_port_id),
    .s_axis_c2h_ctrl_ecc             (axis_qdma_c2h_ctrl_ecc),
    .s_axis_c2h_ctrl_len             (axis_qdma_c2h_ctrl_len),
    .s_axis_c2h_ctrl_qid             (axis_qdma_c2h_ctrl_qid),
    .s_axis_c2h_ctrl_has_cmpt        (axis_qdma_c2h_ctrl_has_cmpt),
    .s_axis_c2h_mty                  (axis_qdma_c2h_mty),
    .s_axis_c2h_tready               (axis_qdma_c2h_tready),

    .s_axis_cpl_tvalid               (axis_qdma_cpl_tvalid),
    .s_axis_cpl_tdata                (axis_qdma_cpl_tdata),
    .s_axis_cpl_size                 (axis_qdma_cpl_size),
    .s_axis_cpl_dpar                 (axis_qdma_cpl_dpar),
    .s_axis_cpl_ctrl_qid             (axis_qdma_cpl_ctrl_qid),
    .s_axis_cpl_ctrl_cmpt_type       (axis_qdma_cpl_ctrl_cmpt_type),
    .s_axis_cpl_ctrl_wait_pld_pkt_id (axis_qdma_cpl_ctrl_wait_pld_pkt_id),
    .s_axis_cpl_ctrl_port_id         (axis_qdma_cpl_ctrl_port_id),
    .s_axis_cpl_ctrl_marker          (axis_qdma_cpl_ctrl_marker),
    .s_axis_cpl_ctrl_user_trig       (axis_qdma_cpl_ctrl_user_trig),
    .s_axis_cpl_ctrl_col_idx         (axis_qdma_cpl_ctrl_col_idx),
    .s_axis_cpl_ctrl_err_idx         (axis_qdma_cpl_ctrl_err_idx),
    .s_axis_cpl_ctrl_no_wrb_marker   (axis_qdma_cpl_ctrl_no_wrb_marker),
    .s_axis_cpl_tready               (axis_qdma_cpl_tready),

    .h2c_byp_out_vld                 (h2c_byp_out_vld),
    .h2c_byp_out_dsc                 (h2c_byp_out_dsc),
    .h2c_byp_out_st_mm               (h2c_byp_out_st_mm),
    .h2c_byp_out_dsc_sz              (h2c_byp_out_dsc_sz),
    .h2c_byp_out_qid                 (h2c_byp_out_qid),
    .h2c_byp_out_error               (h2c_byp_out_error),
    .h2c_byp_out_func                (h2c_byp_out_func),
    .h2c_byp_out_cidx                (h2c_byp_out_cidx),
    .h2c_byp_out_port_id             (h2c_byp_out_port_id),
    .h2c_byp_out_fmt                 (h2c_byp_out_fmt),
    .h2c_byp_out_rdy                 (h2c_byp_out_rdy),

    .h2c_byp_in_st_vld               (h2c_byp_in_st_vld),
    .h2c_byp_in_st_addr              (h2c_byp_in_st_addr),
    .h2c_byp_in_st_len               (h2c_byp_in_st_len),
    .h2c_byp_in_st_eop               (h2c_byp_in_st_eop),
    .h2c_byp_in_st_sop               (h2c_byp_in_st_sop),
    .h2c_byp_in_st_mrkr_req          (h2c_byp_in_st_mrkr_req),
    .h2c_byp_in_st_port_id           (h2c_byp_in_st_port_id),
    .h2c_byp_in_st_sdi               (h2c_byp_in_st_sdi),
    .h2c_byp_in_st_qid               (h2c_byp_in_st_qid),
    .h2c_byp_in_st_error             (h2c_byp_in_st_error),
    .h2c_byp_in_st_func              (h2c_byp_in_st_func),
    .h2c_byp_in_st_cidx              (h2c_byp_in_st_cidx),
    .h2c_byp_in_st_no_dma            (h2c_byp_in_st_no_dma),
    .h2c_byp_in_st_rdy               (h2c_byp_in_st_rdy),

    .c2h_byp_out_vld                 (c2h_byp_out_vld),
    .c2h_byp_out_dsc                 (c2h_byp_out_dsc),
    .c2h_byp_out_st_mm               (c2h_byp_out_st_mm),
    .c2h_byp_out_qid                 (c2h_byp_out_qid),
    .c2h_byp_out_dsc_sz              (c2h_byp_out_dsc_sz),
    .c2h_byp_out_error               (c2h_byp_out_error),
    .c2h_byp_out_func                (c2h_byp_out_func),
    .c2h_byp_out_cidx                (c2h_byp_out_cidx),
    .c2h_byp_out_port_id             (c2h_byp_out_port_id),
    .c2h_byp_out_fmt                 (c2h_byp_out_fmt),
    .c2h_byp_out_pfch_tag            (c2h_byp_out_pfch_tag),
    .c2h_byp_out_rdy                 (c2h_byp_out_rdy),

    .c2h_byp_in_st_csh_vld           (c2h_byp_in_st_csh_vld),
    .c2h_byp_in_st_csh_addr          (c2h_byp_in_st_csh_addr),
    .c2h_byp_in_st_csh_port_id       (c2h_byp_in_st_csh_port_id),
    .c2h_byp_in_st_csh_qid           (c2h_byp_in_st_csh_qid),
    .c2h_byp_in_st_csh_error         (c2h_byp_in_st_csh_error),
    .c2h_byp_in_st_csh_func          (c2h_byp_in_st_csh_func),
    .c2h_byp_in_st_csh_pfch_tag      (c2h_byp_in_st_csh_pfch_tag),
    .c2h_byp_in_st_csh_rdy           (c2h_byp_in_st_csh_rdy),

    .pcie_refclk                     (pcie_refclk),
    .pcie_refclk_gt                  (pcie_refclk_gt),
    .pcie_rstn                       (pcie_rstn),
    .user_lnk_up                     (user_lnk_up),
    .phy_ready                       (phy_ready),

    .soft_reset_n                    (axil_aresetn),

    .axil_aclk                       (axil_aclk),
    .axis_aclk                       (axis_aclk),

`ifdef __au55n__
    .ref_clk_100mhz                  (ref_clk_100mhz),
`elsif __au55c__
    .ref_clk_100mhz                  (ref_clk_100mhz),
`elsif __au50__
    .ref_clk_100mhz                  (ref_clk_100mhz),
`elsif __au280__
    .ref_clk_100mhz                  (ref_clk_100mhz),
`endif

    .c4_axis_hw_rstn                 (c4_axis_hw_rstn),
    .aresetn                         (powerup_rstn)
  );
`else // !`ifdef __synthesis__
  initial begin
    axil_aclk = 1'b1;
    axis_aclk = 1'b1;
  
`ifdef __au55n__
    ref_clk_100mhz = 1'b1;
`elsif __au55c__
    ref_clk_100mhz = 1'b1;
`elsif __au50__
    ref_clk_100mhz = 1'b1;
`elsif __au280__
    ref_clk_100mhz = 1'b1;
`endif
  end

  always #4000ps axil_aclk = ~axil_aclk;
  always #2000ps axis_aclk = ~axis_aclk;

`ifdef __au55n__
  always #5000ps ref_clk_100mhz = ~ref_clk_100mhz;
`elsif __au55c__
  always #5000ps ref_clk_100mhz = ~ref_clk_100mhz;
`elsif __au50__
  always #5000ps ref_clk_100mhz = ~ref_clk_100mhz;
`elsif __au280__
  always #5000ps ref_clk_100mhz = ~ref_clk_100mhz;
`endif

  assign axis_qdma_h2c_tvalid                 = s_axis_qdma_h2c_tvalid;
  assign axis_qdma_h2c_tdata                  = s_axis_qdma_h2c_tdata;
  assign axis_qdma_h2c_tcrc                   = s_axis_qdma_h2c_tcrc;
  assign axis_qdma_h2c_tlast                  = s_axis_qdma_h2c_tlast;
  assign axis_qdma_h2c_tuser_qid              = s_axis_qdma_h2c_tuser_qid;
  assign axis_qdma_h2c_tuser_port_id          = s_axis_qdma_h2c_tuser_port_id;
  assign axis_qdma_h2c_tuser_err              = s_axis_qdma_h2c_tuser_err;
  assign axis_qdma_h2c_tuser_mdata            = s_axis_qdma_h2c_tuser_mdata;
  assign axis_qdma_h2c_tuser_mty              = s_axis_qdma_h2c_tuser_mty;
  assign axis_qdma_h2c_tuser_zero_byte        = s_axis_qdma_h2c_tuser_zero_byte;
  assign s_axis_qdma_h2c_tready               = axis_qdma_h2c_tready;

  assign m_axis_qdma_c2h_tvalid               = axis_qdma_c2h_tvalid;
  assign m_axis_qdma_c2h_tdata                = axis_qdma_c2h_tdata;
  assign m_axis_qdma_c2h_tcrc                 = axis_qdma_c2h_tcrc;
  assign m_axis_qdma_c2h_tlast                = axis_qdma_c2h_tlast;
  assign m_axis_qdma_c2h_ctrl_marker          = axis_qdma_c2h_ctrl_marker;
  assign m_axis_qdma_c2h_ctrl_port_id         = axis_qdma_c2h_ctrl_port_id;
  assign m_axis_qdma_c2h_ctrl_ecc             = axis_qdma_c2h_ctrl_ecc;
  assign m_axis_qdma_c2h_ctrl_len             = axis_qdma_c2h_ctrl_len;
  assign m_axis_qdma_c2h_ctrl_qid             = axis_qdma_c2h_ctrl_qid;
  assign m_axis_qdma_c2h_ctrl_has_cmpt        = axis_qdma_c2h_ctrl_has_cmpt;
  assign m_axis_qdma_c2h_mty                  = axis_qdma_c2h_mty;
  assign axis_qdma_c2h_tready                 = m_axis_qdma_c2h_tready;

  assign m_axis_qdma_cpl_tvalid               = axis_qdma_cpl_tvalid;
  assign m_axis_qdma_cpl_tdata                = axis_qdma_cpl_tdata;
  assign m_axis_qdma_cpl_size                 = axis_qdma_cpl_size;
  assign m_axis_qdma_cpl_dpar                 = axis_qdma_cpl_dpar;
  assign m_axis_qdma_cpl_ctrl_qid             = axis_qdma_cpl_ctrl_qid;
  assign m_axis_qdma_cpl_ctrl_cmpt_type       = axis_qdma_cpl_ctrl_cmpt_type;
  assign m_axis_qdma_cpl_ctrl_wait_pld_pkt_id = axis_qdma_cpl_ctrl_wait_pld_pkt_id;
  assign m_axis_qdma_cpl_ctrl_port_id         = axis_qdma_cpl_ctrl_port_id;
  assign m_axis_qdma_cpl_ctrl_marker          = axis_qdma_cpl_ctrl_marker;
  assign m_axis_qdma_cpl_ctrl_user_trig       = axis_qdma_cpl_ctrl_user_trig;
  assign m_axis_qdma_cpl_ctrl_col_idx         = axis_qdma_cpl_ctrl_col_idx;
  assign m_axis_qdma_cpl_ctrl_err_idx         = axis_qdma_cpl_ctrl_err_idx;
  assign m_axis_qdma_cpl_ctrl_no_wrb_marker   = axis_qdma_cpl_ctrl_no_wrb_marker;
  assign axis_qdma_cpl_tready                 = m_axis_qdma_cpl_tready;
`endif

  // BAR2 addresses are already rebased by system_config. QDMA1's region
  // is smaller than QDMA0's. These are the only queue pairs supported.
  localparam [31:0] C4_BASE = QDMA_ID == 0 ? 32'h4000 : 32'h2000;
  localparam [31:0] C4_PF0 = 32'h00000001;
  localparam [31:0] C4_PF1 = 32'h00400001;
  localparam [319:0] C4_KEY =
    320'h7C9C37DE18DC4386D9270F6F260374B8BFD0404B7872E224DC1B91BB011BA7A6376CC87ED6E31417;

  // Local resets invalidate the grant even if the Arm kept sys_cfg alive.
  // Async assertion, independent synchronized release. Do not use this
  // signal to cancel an outstanding AXI-Lite response on the shared bus.
  wire c4_local_rstn = c4_port_rstn && c4_axis_hw_rstn && axil_aresetn && axil_cfg_aresetn;
  wire c4_cfg_rstn;
  xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1)) c4_cfg_reset (
    .src_arst(c4_local_rstn), .dest_clk(axil_cfg_aclk), .dest_arst(c4_cfg_rstn));

  // Independent levels. Each acknowledgment is one bit and is held until
  // the matching request returns to zero. Never transfer a queue bus here.
  wire [7:0] c4_feedback, c4_levels;
  xpm_cdc_array_single #(.WIDTH(8),.DEST_SYNC_FF(3),.SRC_INPUT_REG(1),.INIT_SYNC_FF(1))
    c4_return_sync (.src_clk(axis_aclk),.src_in(c4_feedback),
                    .dest_clk(axil_cfg_aclk),.dest_out(c4_levels));
  wire c4_cfg_test;
  xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
    c4_test_sync (.src_clk(1'b0),.src_in(c4_test_active),
                  .dest_clk(axil_cfg_aclk),.dest_out(c4_cfg_test));
  wire c4_on      = c4_levels[0] && c4_cfg_rstn;
  wire c4_drain   = c4_levels[1];
  wire c4_fault   = c4_levels[2];
  wire c4_test    = c4_levels[3] || c4_cfg_test;
  wire c4_link_up = c4_levels[4];
  wire c4_init_ok = c4_levels[5];
  wire c4_ack_ok  = c4_levels[6];
  wire c4_ack_no  = c4_levels[7];

  // AXI-Lite independently accepts AW and W. Keep responses during module
  // reset. A shared bus reset discards both halves, like the upstream xbar.
  reg c4_aw = 0, c4_w = 0, c4_b = 0, c4_r = 0;
  reg [31:0] c4_addr = 0, c4_write_data = 0, c4_data = 0;
  assign s_axil_awready = axil_cfg_aresetn && !c4_aw && !c4_b;
  assign s_axil_wready  = axil_cfg_aresetn && !c4_w && !c4_b;
  assign s_axil_arready = axil_cfg_aresetn && !c4_r;
  assign s_axil_bvalid = c4_b;
  assign s_axil_rvalid = c4_r;
  assign s_axil_rdata = c4_data;
  assign s_axil_bresp = 2'b00;
  assign s_axil_rresp = 2'b00;
  wire c4_accept_aw = s_axil_awvalid && s_axil_awready;
  wire c4_accept_w  = s_axil_wvalid && s_axil_wready;
  wire c4_write = c4_aw && c4_w;

  // Two-phase user command with a bounded preparation window. The first
  // BAR write is a software declaration that BOTH QDMA queues are ready.
  // This logic has no direct access to the QDMA context table in BAR0.
  reg c4_fresh_aw=0, c4_fresh_w=0, c4_prepared=0, c4_rejected=0;
  reg c4_go=0, c4_stop=0;
  reg [23:0] c4_age=0;
  reg [31:0] c4_seq=0;
  reg [2:0] c4_result=0;
  reg [3:0] c4_warm=0;
  wire c4_busy = c4_go || c4_stop || c4_ack_ok || c4_ack_no;
  wire c4_ready = (QDMA_ID == 0) && c4_cfg_rstn && (&c4_warm) &&
                  c4_init_ok && c4_link_up && !c4_test && !c4_fault &&
                  !c4_on && !c4_drain && !c4_busy;
  wire c4_armed = c4_prepared && c4_ready && !(&c4_age);
  wire [31:0] c4_status = {24'd0,c4_link_up,c4_fault,c4_test,c4_drain,
                            c4_armed,c4_busy,c4_ready,c4_on};

  // Never mistake RESP=OKAY (transport only) for a successful command.
  // c4_seq counts replies from the 250 MHz domain only. Read result AND
  // status after BUSY clears. A local reset invalidates the entire epoch.
  always @(posedge axil_cfg_aclk or negedge c4_cfg_rstn) begin
    if (!c4_cfg_rstn) begin
      c4_fresh_aw <= 0;
      c4_fresh_w <= 0;
      c4_go <= 0;
      c4_stop <= 0;
      c4_rejected <= 0;
      c4_prepared <= 0;
      c4_age <= 0;
      c4_result <= 0;
      c4_seq <= 0;
      c4_warm <= 0;
    end else begin
      if (!(&c4_warm)) c4_warm <= c4_warm + 1'b1;
      if (c4_accept_aw) c4_fresh_aw <= 1;
      if (c4_accept_w) c4_fresh_w <= 1;
      if (!c4_ready || (&c4_age)) c4_prepared <= 0;
      if (c4_prepared && !(&c4_age)) c4_age <= c4_age + 1'b1;

      if (c4_write) begin
        c4_fresh_aw <= 0;
        c4_fresh_w <= 0;
        c4_prepared <= 0;
        if (QDMA_ID != 0 || !c4_fresh_aw || !c4_fresh_w || c4_busy) begin
          c4_rejected <= 1;
          if (!c4_busy) c4_result <= 4;
        end else if (c4_addr == 32'h4020 && c4_write_data == 32'h43344152 && c4_ready) begin
          c4_prepared <= 1;
          c4_age <= 0;
          c4_result <= 1;
        end else if (c4_addr == 32'h4024 && c4_write_data == 32'h4334474F && c4_armed) begin
          c4_go <= 1;
          c4_result <= 0;
        end else if (c4_addr == 32'h4028 && c4_write_data == 32'h43345354 &&
                     (&c4_warm) && c4_init_ok) begin
          c4_stop <= 1;
          c4_result <= 0;
        end else begin
          c4_rejected <= 1;
          c4_result <= 4;
        end
      end

      if ((c4_go || c4_stop) && (c4_ack_ok || c4_ack_no)) begin
        c4_seq <= c4_seq + 1'b1;
        c4_result <= c4_ack_no ? 3'd4 : (c4_go ? 3'd2 : 3'd3);
        if (c4_ack_no) c4_rejected <= 1;
        c4_go <= 0;
        c4_stop <= 0;
      end
    end
  end

  function automatic [31:0] c4_read(input [31:0] addr);
    begin
      c4_read = 32'hDEADBEEF;
      case (addr)
        32'h0000: c4_read = c4_on ? C4_PF0 : 32'd0;
        32'h1000: c4_read = c4_on ? C4_PF1 : 32'd0;
        C4_BASE:          c4_read = 32'h4E364334;
        C4_BASE + 32'h4:  c4_read = (QDMA_ID == 0) ? 32'd1 : 32'd0;
        C4_BASE + 32'h8:  c4_read = (QDMA_ID == 0) ? C4_PF0 : 32'd0;
        C4_BASE + 32'hC:  c4_read = (QDMA_ID == 0) ? C4_PF1 : 32'd0;
        C4_BASE + 32'h10: c4_read = {31'b0,c4_rejected};
        C4_BASE + 32'h14: c4_read = c4_status;
        C4_BASE + 32'h18: c4_read = c4_seq;
        C4_BASE + 32'h1C: c4_read = {29'd0,c4_result};
        default: if (addr < 32'h2000 && addr[1:0] == 2'd0) begin
          if (addr[11:9] == 3'b010) c4_read = 0;
          if (addr[11:0] >= 12'h600 && addr[11:0] < 12'h628)
            c4_read = C4_KEY[addr[5:2]*32 +: 32];
        end
      endcase
    end
  endfunction

  always @(posedge axil_cfg_aclk) begin
    if (!axil_cfg_aresetn) begin
      c4_aw <= 0;
      c4_w <= 0;
      c4_b <= 0;
      c4_r <= 0;
      c4_data <= 0;
    end else begin
      if (c4_accept_aw) begin
        c4_aw <= 1;
        c4_addr <= s_axil_awaddr;
      end
      if (c4_accept_w) begin
        c4_w <= 1;
        c4_write_data <= s_axil_wdata;
      end
      if (c4_b && s_axil_bready) c4_b <= 0;
      if (c4_write) begin
        c4_aw <= 0;
        c4_w <= 0;
        c4_b <= 1;
      end
      if (c4_r && s_axil_rready) c4_r <= 0;
      if (s_axil_arvalid && s_axil_arready) begin
        c4_r <= 1;
        c4_data <= c4_read(s_axil_araddr);
      end
    end
  end

  generate if (QDMA_ID != 0) begin : c4_arm
    // Terminate H2C and C2H interfaces to QDMA IP
    assign axis_qdma_h2c_tready               = 1'b0;

    assign axis_qdma_c2h_tvalid               = 1'b0;
    assign axis_qdma_c2h_tdata                = 0;
    assign axis_qdma_c2h_tcrc                 = 0;
    assign axis_qdma_c2h_tlast                = 1'b0;
    assign axis_qdma_c2h_ctrl_marker          = 1'b0;
    assign axis_qdma_c2h_ctrl_port_id         = 0;
    assign axis_qdma_c2h_ctrl_ecc             = 0;
    assign axis_qdma_c2h_ctrl_len             = 0;
    assign axis_qdma_c2h_ctrl_qid             = 0;
    assign axis_qdma_c2h_ctrl_has_cmpt        = 1'b0;
    assign axis_qdma_c2h_mty                  = 0;

    assign axis_qdma_cpl_tvalid               = 1'b0;
    assign axis_qdma_cpl_tdata                = 0;
    assign axis_qdma_cpl_size                 = 0;
    assign axis_qdma_cpl_dpar                 = 0;
    assign axis_qdma_cpl_ctrl_qid             = 0;
    assign axis_qdma_cpl_ctrl_cmpt_type       = 0;
    assign axis_qdma_cpl_ctrl_wait_pld_pkt_id = 0;
    assign axis_qdma_cpl_ctrl_port_id         = 0;
    assign axis_qdma_cpl_ctrl_marker          = 1'b0;
    assign axis_qdma_cpl_ctrl_user_trig       = 1'b0;
    assign axis_qdma_cpl_ctrl_col_idx         = 0;
    assign axis_qdma_cpl_ctrl_err_idx         = 0;
    assign axis_qdma_cpl_ctrl_no_wrb_marker   = 1'b0;

    // Terminate H2C and C2H interfaces of the shell
    assign m_axis_h2c_tvalid     = 1'b0;
    assign m_axis_h2c_tdata      = 0;
    assign m_axis_h2c_tkeep      = 0;
    assign m_axis_h2c_tlast      = 1'b0;
    assign m_axis_h2c_tuser_size = 0;
    assign m_axis_h2c_tuser_src  = 0;
    assign m_axis_h2c_tuser_dst  = 0;

    assign s_axis_c2h_tready     = {NUM_PHYS_FUNC{1'b0}};
    assign c4_data_active = 1'b0;
    assign c4_feedback = 0;
  end else begin : c4_host
    // Host only. All following stream logic runs on QDMA0 axis_aclk.
    if (NUM_PHYS_FUNC != 2 || NUM_QUEUE < 65 || USE_PHYS_FUNC != 1)
      initial $fatal(1, "C4 requires two PFs, QIDs 0 and 64");

    wire c4_axis_rstn;
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
      local_reset (.src_arst(c4_local_rstn), .dest_clk(axis_aclk), .dest_arst(c4_axis_rstn));
    wire do_go, do_stop, in_test, link_up;
    xpm_cdc_array_single #(.WIDTH(2),.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
      request_sync (.src_clk(axil_cfg_aclk), .src_in({c4_go,c4_stop}),
                    .dest_clk(axis_aclk), .dest_out({do_go,do_stop}));
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
      test_sync (.src_clk(1'b0),.src_in(c4_test_active),.dest_clk(axis_aclk),.dest_out(in_test));
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
      link_sync (.src_clk(1'b0),.src_in(c4_link),.dest_clk(axis_aclk),.dest_out(link_up));

    reg [5:0] startup=0, quiet=0;
    reg [15:0] opening_age=0;
    reg active=0, opening=0, draining=0, fault=0, lost=0, ack_ok=0, ack_no=0;
    wire settled = &startup;
    wire admit = active && !draining && !lost;
    wire drained, h2c_invalid;
    // lease releases only the private host datapath. The reported ACTIVE
    // and effective QCONF stay zero throughout the physical startup handshake.
    // A registered lease stays high across opening -> active without an
    // asynchronous runt pulse at the stream reset inputs.
    reg lease=0;
    assign c4_data_active = lease;
    wire cooled = &quiet;
    wire abort_epoch = active && (!link_up || !c4_path_ready);
    assign c4_feedback = {ack_no,ack_ok,settled && (cooled || active),
                          link_up,in_test,fault,draining,active};

    always @(posedge axis_aclk or negedge c4_axis_rstn) begin
      if (!c4_axis_rstn) begin
        startup<=0; quiet<=0; opening_age<=0; lease<=0;
        active<=0; opening<=0; draining<=0; fault<=0; lost<=0;
        ack_ok<=0; ack_no<=0;
      end else begin
        if (!settled) startup<=startup+1'b1;
        if (c4_data_active) quiet<=0;
        else if (!cooled) quiet<=quiet+1'b1;

        if (!do_go && !do_stop) begin ack_ok<=0; ack_no<=0; end
        if (settled && h2c_invalid) fault<=1;
        if (abort_epoch) begin
          // A broken MAC/adapter or PCIe lease cannot acknowledge a clean
          // stop. Require controlled hard-IP and queue recovery. Keep DMA
          // buffers pinned. Never recycle the partial packet as a new one.
          active<=0; draining<=0; lost<=1; fault<=1; lease<=0;
          if (do_stop && !ack_ok) ack_no<=1;
        end else if (active) begin
          if (in_test || do_stop || fault || h2c_invalid) draining<=1;
          if (draining && drained && c4_path_empty) begin
            active<=0; draining<=0; lease<=0;
          end
        end else if (opening) begin
          opening_age<=opening_age+1'b1;
          if (!do_go || in_test || fault || !link_up || axis_qdma_h2c_tvalid || (&opening_age)) begin
            opening<=0; ack_no<=1; lease<=0;
            if (&opening_age) begin lost<=1; fault<=1; end
          end else if (c4_path_ready && c4_path_empty && drained) begin
            active<=1; opening<=0; ack_ok<=1;
          end
        end else if (settled && !ack_ok && !ack_no) begin
          if (do_stop) begin
            if (lost) ack_no<=1;
            else if (cooled) ack_ok<=1;
          end else if (do_go) begin
            if (!in_test && !fault && link_up && cooled &&
                !axis_qdma_h2c_tvalid && drained) begin
              opening<=1; opening_age<=0; lease<=1;
            end else ack_no<=1;
          end
        end
      end
    end

    // One shared staging register and a full slice per PF. Retain the first
    // beat's absolute QID and size through TLAST, including backpressure.
    // An unexpected new H2C transfer while closed cannot be queued and
    // replayed on the next START. Require a local reset to recover.
    reg tx_packet=0, tx_pf=0;
    reg [15:0] tx_size=0;
    wire tx_legal = axis_qdma_h2c_tuser_qid == 11'd0 || axis_qdma_h2c_tuser_qid == 11'd64;
    wire tx_dest = tx_packet ? tx_pf : axis_qdma_h2c_tuser_qid[6];
    wire [15:0] tx_length = tx_packet ? tx_size : axis_qdma_h2c_tuser_mdata[15:0];
    wire tx_legal_start = tx_legal && !axis_qdma_h2c_tuser_zero_byte && !axis_qdma_h2c_tuser_err &&
                          tx_length >= MIN_PKT_LEN && tx_length <= MAX_PKT_LEN;
    wire tx_accept = !lost && (tx_packet || (admit && tx_legal_start));
    wire [1:0] tx_ready;
    reg stage_valid=0, stage_last=0, stage_pf=0;
    reg [511:0] stage_data;
    reg [15:0] stage_size;
    wire stage_free = !stage_valid || tx_ready[stage_pf];
    wire [5:0] tx_unused = 6'b0 - stage_size[5:0];
    wire [63:0] tx_keep = stage_last ? (64'hFFFFFFFFFFFFFFFF >> tx_unused) :
                                      64'hFFFFFFFFFFFFFFFF;
    assign axis_qdma_h2c_tready = tx_accept && stage_free;
    assign h2c_invalid = axis_qdma_h2c_tvalid && !tx_packet && (!admit || !tx_legal_start);
    // Keep the descriptor/QID checks off the high-fanout data enable.
    always @(posedge axis_aclk) begin
      if (stage_free) begin
        stage_data <= axis_qdma_h2c_tdata;
        stage_size <= tx_length;
        stage_last <= axis_qdma_h2c_tlast;
        stage_pf <= tx_dest;
      end
      if (!c4_axis_rstn) stage_valid <= 0;
      else if (stage_free) stage_valid <= axis_qdma_h2c_tvalid && tx_accept;
    end
    always @(posedge axis_aclk) begin
      if (!c4_axis_rstn) begin
        tx_packet <= 0;
        tx_pf <= 0;
        tx_size <= 0;
      end else if (axis_qdma_h2c_tvalid && axis_qdma_h2c_tready) begin
        tx_packet <= !axis_qdma_h2c_tlast;
        tx_pf <= tx_dest;
        tx_size <= tx_length;
      end
    end

    // Track accepted RX packets per PF until the completion itself is
    // accepted by QDMA. 512 completion slots plus register slices fit in
    // ten bits. No hash FIFO is needed for a single fixed queue per PF.
    wire [1:0] axis_c2h_tvalid, axis_c2h_tlast, axis_c2h_tready;
    wire [1023:0] axis_c2h_tdata;
    wire [31:0] axis_c2h_tuser_size;
    wire [21:0] axis_c2h_tuser_qid;
    wire c2h_status_valid;
    wire [15:0] c2h_status_bytes;
    wire [1:0] c2h_status_func_id;
    wire [1:0] rx_idle;
    wire cpl_commit = axis_qdma_cpl_tvalid && axis_qdma_cpl_tready;

    for (genvar p=0; p<2; p++) begin : c4_pf
      localparam [10:0] QUEUE = p == 0 ? 11'd0 : 11'd64;
      axi_stream_register_slice #(.TDATA_W(512),.TUSER_W(16),.MODE("full"))
        tx_slice (.s_axis_tvalid(stage_valid && stage_pf == p),
                  .s_axis_tready(tx_ready[p]), .s_axis_tdata(stage_data),
                  .s_axis_tlast(stage_last), .s_axis_tuser(stage_size),
                  .s_axis_tkeep(tx_keep), .s_axis_tid(8'd0), .s_axis_tdest(4'd0),
                  .m_axis_tvalid(m_axis_h2c_tvalid[p]), .m_axis_tready(m_axis_h2c_tready[p]),
                  .m_axis_tdata(m_axis_h2c_tdata[p*512+:512]), .m_axis_tlast(m_axis_h2c_tlast[p]),
                  .m_axis_tuser(m_axis_h2c_tuser_size[p*16+:16]), .m_axis_tid(), .m_axis_tdest(),
                  .m_axis_tkeep(m_axis_h2c_tkeep[p*64+:64]),
                  .aclk(axis_aclk),.aresetn(c4_axis_rstn));
      assign m_axis_h2c_tuser_src[p*16+:16] = 16'h1 << p;
      assign m_axis_h2c_tuser_dst[p*16+:16] = 0;

      reg rx_packet=0, rx_admitted=0;
      reg [9:0] outstanding=0;
      wire forward_rx = rx_packet ? rx_admitted : admit;
      wire available;
      // Drain disabled traffic into a discard sink, including the tail
      // of a discarded frame if the next START arrives mid-frame.
      assign s_axis_c2h_tready[p] = c4_axis_rstn && (forward_rx ? available : 1'b1);
      wire rx_accept = s_axis_c2h_tvalid[p] && s_axis_c2h_tready[p];
      wire begin_rx = rx_accept && !rx_packet && forward_rx;
      wire finish_rx = cpl_commit && axis_qdma_cpl_ctrl_qid == QUEUE;
      assign rx_idle[p] = outstanding == 0;
      always @(posedge axis_aclk) begin
        if (!c4_axis_rstn) begin
          rx_packet <= 0;
          rx_admitted <= 0;
          outstanding <= 0;
        end else begin
          if (!c4_data_active) begin
            rx_packet <= 0;
            rx_admitted <= 0;
          end else if (rx_accept) begin
            rx_packet <= !s_axis_c2h_tlast[p];
            rx_admitted <= forward_rx;
          end
          case ({begin_rx,finish_rx})
            2'b10: outstanding <= outstanding + 1'b1;
            2'b01: outstanding <= outstanding - 1'b1;
            default: ;
          endcase
        end
      end
      axi_stream_register_slice #(.TDATA_W(512),.TUSER_W(16),.MODE("full"))
        rx_slice (.s_axis_tvalid(s_axis_c2h_tvalid[p] && forward_rx), .s_axis_tready(available),
                  .s_axis_tdata(s_axis_c2h_tdata[p*512+:512]), .s_axis_tlast(s_axis_c2h_tlast[p]),
                  .s_axis_tkeep(s_axis_c2h_tkeep[p*64+:64]), .s_axis_tid(8'd0), .s_axis_tdest(4'd0),
                  .s_axis_tuser(s_axis_c2h_tuser_size[p*16+:16]),
                  .m_axis_tvalid(axis_c2h_tvalid[p]), .m_axis_tready(axis_c2h_tready[p]),
                  .m_axis_tdata(axis_c2h_tdata[p*512+:512]), .m_axis_tlast(axis_c2h_tlast[p]),
                  .m_axis_tuser(axis_c2h_tuser_size[p*16+:16]), .m_axis_tid(), .m_axis_tdest(),
                  .m_axis_tkeep(), .aclk(axis_aclk),.aresetn(c4_axis_rstn));
      assign axis_c2h_tuser_qid[p*11+:11] = QUEUE;
    end

    assign drained = (&rx_idle) && !tx_packet && !stage_valid && !(|m_axis_h2c_tvalid) &&
                     !axis_qdma_c2h_tvalid && !axis_qdma_cpl_tvalid;

    qdma_subsystem_c2h #(
      .NUM_PHYS_FUNC (NUM_PHYS_FUNC)
    ) c2h_inst (
      .s_axis_c2h_tvalid                    (axis_c2h_tvalid),
      .s_axis_c2h_tdata                     (axis_c2h_tdata),
      .s_axis_c2h_tlast                     (axis_c2h_tlast),
      .s_axis_c2h_tuser_size                (axis_c2h_tuser_size),
      .s_axis_c2h_tuser_qid                 (axis_c2h_tuser_qid),
      .s_axis_c2h_tready                    (axis_c2h_tready),

      .m_axis_qdma_c2h_tvalid               (axis_qdma_c2h_tvalid),
      .m_axis_qdma_c2h_tdata                (axis_qdma_c2h_tdata),
      .m_axis_qdma_c2h_tcrc                 (axis_qdma_c2h_tcrc),
      .m_axis_qdma_c2h_tlast                (axis_qdma_c2h_tlast),
      .m_axis_qdma_c2h_ctrl_marker          (axis_qdma_c2h_ctrl_marker),
      .m_axis_qdma_c2h_ctrl_port_id         (axis_qdma_c2h_ctrl_port_id),
      .m_axis_qdma_c2h_ctrl_ecc             (axis_qdma_c2h_ctrl_ecc),
      .m_axis_qdma_c2h_ctrl_len             (axis_qdma_c2h_ctrl_len),
      .m_axis_qdma_c2h_ctrl_qid             (axis_qdma_c2h_ctrl_qid),
      .m_axis_qdma_c2h_ctrl_has_cmpt        (axis_qdma_c2h_ctrl_has_cmpt),
      .m_axis_qdma_c2h_mty                  (axis_qdma_c2h_mty),
      .m_axis_qdma_c2h_tready               (axis_qdma_c2h_tready),

      .m_axis_qdma_cpl_tvalid               (axis_qdma_cpl_tvalid),
      .m_axis_qdma_cpl_tdata                (axis_qdma_cpl_tdata),
      .m_axis_qdma_cpl_size                 (axis_qdma_cpl_size),
      .m_axis_qdma_cpl_dpar                 (axis_qdma_cpl_dpar),
      .m_axis_qdma_cpl_ctrl_qid             (axis_qdma_cpl_ctrl_qid),
      .m_axis_qdma_cpl_ctrl_cmpt_type       (axis_qdma_cpl_ctrl_cmpt_type),
      .m_axis_qdma_cpl_ctrl_wait_pld_pkt_id (axis_qdma_cpl_ctrl_wait_pld_pkt_id),
      .m_axis_qdma_cpl_ctrl_port_id         (axis_qdma_cpl_ctrl_port_id),
      .m_axis_qdma_cpl_ctrl_marker          (axis_qdma_cpl_ctrl_marker),
      .m_axis_qdma_cpl_ctrl_user_trig       (axis_qdma_cpl_ctrl_user_trig),
      .m_axis_qdma_cpl_ctrl_col_idx         (axis_qdma_cpl_ctrl_col_idx),
      .m_axis_qdma_cpl_ctrl_err_idx         (axis_qdma_cpl_ctrl_err_idx),
      .m_axis_qdma_cpl_ctrl_no_wrb_marker   (axis_qdma_cpl_ctrl_no_wrb_marker),
      .m_axis_qdma_cpl_tready               (axis_qdma_cpl_tready),

      .c2h_status_valid                     (c2h_status_valid),
      .c2h_status_bytes                     (c2h_status_bytes),
      .c2h_status_func_id                   (c2h_status_func_id),

      .axis_aclk                            (axis_aclk),
      .axil_aresetn                         (c4_axis_rstn)
    );
  end endgenerate

endmodule: qdma_subsystem
