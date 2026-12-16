`timescale 1ns/1ps
module trace_axi(
 input aclk,aresetn,m_axi_awready,m_axi_wready,m_axi_bid,m_axi_bvalid,
 input [1:0] m_axi_bresp, output reg m_axi_awvalid=0, m_axi_awid=0,
 output reg [31:0] m_axi_awaddr, m_axi_wdata,output reg [7:0] m_axi_awlen=0,
 output reg m_axi_wvalid=0,m_axi_wlast=1,m_axi_bready=1,output reg [3:0] m_axi_wstrb=15,
 output reg [31:0] m_axi_araddr,output reg m_axi_arid=1,output reg [7:0] m_axi_arlen,
 output reg m_axi_arvalid=0,input m_axi_arready, input m_axi_rid, input [31:0] m_axi_rdata,
 input [1:0] m_axi_rresp,input m_axi_rlast, input m_axi_rvalid,output reg m_axi_rready=0);
 task wr(input [31:0] addr, input [31:0] key, input bad);
 begin
  @(negedge aclk);m_axi_wdata=key; m_axi_wvalid=1;
  @(posedge aclk); if(!m_axi_wready) $fatal(1,"wready");
  @(negedge aclk);m_axi_wvalid=0;
  repeat(3) @(negedge aclk);
  m_axi_awaddr=addr; m_axi_awvalid=1;
  @(posedge aclk); if(!m_axi_awready) $fatal(1,"awready");
  @(negedge aclk); m_axi_awvalid=0;
  while(!m_axi_bvalid) @(negedge aclk);
  if(m_axi_bresp !== {bad,1'b0}) $fatal(1,"bresp %h",m_axi_bresp);
 end endtask
 task rd(input [31:0] addr,input integer n);
 integer k;
 reg [31:0] v;
 begin
  @(negedge aclk);m_axi_araddr=addr;m_axi_arlen=n-1;m_axi_arvalid=1;
  @(posedge aclk);if(!m_axi_arready) $fatal(1,"ARREADY");
  @(negedge aclk);m_axi_arvalid=0;
  for(k=0;k<n;k=k+1) begin
   while (!m_axi_rvalid) @(negedge aclk);
   if(m_axi_rlast!=(k==n-1) || m_axi_rid!=1 || m_axi_rresp!=0) $fatal(1,"AXI");
   v=m_axi_rdata;
   repeat (2) @(negedge aclk);
   if(v!==m_axi_rdata || !m_axi_rvalid) $fatal(1,"stall");
   tb.seen[k]=v;
   m_axi_rready=1;
   @(negedge aclk);m_axi_rready=0;
  end
 end endtask
endmodule
