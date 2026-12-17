// Simulation-only model appended to the sealed d8_qdma ANSI port declarations.
  reg axis=0, axil=0, write_cmd=0, hv=0, hl=0;
  reg [31:0] addr=0, value=0;
  reg [15:0] hn=0;
  reg [511:0] hd=0;
  always #2 axis=~axis;
  always #4 axil=~axil;
  assign axis_aclk=axis;
  assign axil_aclk=axil;
  assign user_lnk_up=pcie_rstn;
  assign phy_ready=pcie_rstn;
  assign aresetn=pcie_rstn;
  assign c4_axis_hw_rstn=pcie_rstn;
  assign c2h_fault=0;
  assign qsts_vld=0;
  assign qsts_op=0;
  assign qsts_qid=0;
  assign qsts_port_id=0;
  assign qsts_data=0;
  assign m_axil_awvalid=write_cmd;
  assign m_axil_wvalid=write_cmd;
  assign m_axil_awaddr=addr;
  assign m_axil_wdata=value;
  assign m_axil_arvalid=0;
  assign m_axil_araddr=0;
  assign m_axil_bready=1;
  assign m_axil_rready=1;
  assign m_axis_h2c_tvalid=hv;
  assign m_axis_h2c_tlast=hl;
  assign m_axis_h2c_tdata=hd;
  assign m_axis_h2c_tuser_mdata={16'd0,hn};
  assign m_axis_h2c_tuser_qid=0;
  assign m_axis_h2c_tuser_port_id=0;
  assign m_axis_h2c_tuser_err=0;
  assign m_axis_h2c_tuser_zero_byte=0;
  assign m_axis_h2c_tuser_mty=hl ? -hn[5:0] : 0;
  assign s_axis_c2h_tready=1;
  assign s_axis_cpl_tready=1;

  task automatic command(input [31:0] a, v);
    @(negedge axil);
    addr=a; value=v; write_cmd=1;
    @(posedge axil);
    if (!(m_axil_awready && m_axil_wready)) $fatal(1,"AXIL busy");
    @(negedge axil);
    write_cmd=0;
    wait(m_axil_bvalid);
    @(posedge axil);
  endtask
endmodule
`default_nettype wire
