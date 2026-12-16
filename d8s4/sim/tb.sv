`timescale 1ns/1ps
// Hard-IP AXI model drives the checked ports. Use the real D8 RTL and staged
// CDC netlist, packet adapters, XPM FIFOs, CRC and ECC on both endpoints.
module d8_port_tb #(parameter int ID=0) (input wire test_active);
  reg host_clk=0, mac=0, run=1, rstn=0, link=0;
  always #(ID ? 2.003 : 2.000) if (run) host_clk=!host_clk;
  always #(ID ? 1.553 : 1.551) mac=!mac;
  reg [31:0] araddr=0, awaddr=0, wdata=0;
  reg arvalid=0, rready=0, awvalid=0, wvalid=0, bready=0;
  reg [3:0] wstrb=15;
  reg rx_ready=1, cpl_ready=1, dropping=0;
  reg status_error=0;
  wire status_valid=dropping || status_error;
  reg [7:0] qsts_op=0;
  reg [63:0] qsts_data=0;
  reg [2:0] qsts_port=0;
  reg [12:0] qsts_qid=0;
  reg qsts_vld=0;
  reg tx_valid=0, tx_last=0;
  reg [511:0] tx_data=0;
  reg [10:0] tx_qid=0;
  reg [31:0] tx_size=0;
  reg [5:0] tx_mty=0;
  wire [511:0] mac_data;
  wire [63:0] mac_keep;
  wire mac_valid, mac_last, mac_err, lease, axil;
  reg mac_ready=1;
  reg [3:0] mac_lease=0;
  always @(posedge mac or negedge lease)
    if (!lease) mac_lease<=0;
    else mac_lease<={mac_lease[2:0],1'b1};
  wire [31:0] mac_araddr, mac_rdata, mon_addr, mon_data;
  wire mac_arvalid,mac_rready,mac_arready,mac_rvalid;
  wire mon_req,mon_ack,mon_valid,mon_ready;
  wire [1:0] mac_rresp,mon_resp;
  wire mod_rstn, mod_done, mon_rstn, mac_rstn;
  generic_reset #(.NUM_INPUT_CLK(2),.RESET_DURATION(100))
    rmac(.mod_rstn(mod_rstn),.mod_rst_done(mod_done),.clk({mac,axil}),.rstn({mac_rstn,mon_rstn}));
  cmac_subsystem_address_map mux(
    .s_axil_awready(),.s_axil_wready(),.s_axil_bvalid(),.s_axil_bresp(),
    .m_axil_cmac_awvalid(),.m_axil_cmac_awaddr(),.m_axil_cmac_wvalid(),.m_axil_cmac_wdata(),
    .m_axil_cmac_bready(),.m_axil_qsfp_awaddr(),.m_axil_qsfp_awvalid(),.m_axil_qsfp_wvalid(),
    .m_axil_qsfp_wdata(),.m_axil_qsfp_bready(),.m_axil_qsfp_araddr(),.m_axil_qsfp_arvalid(),
    .m_axil_qsfp_rready(),
    .s_axil_awvalid(1'b0),.s_axil_awaddr(32'b0),.s_axil_wvalid(1'b0),
    .s_axil_wdata(32'b0),.s_axil_bready(1'b1),
    .s_axil_araddr(mac_araddr),.s_axil_arready(mac_arready),.s_axil_arvalid(mac_arvalid),
    .s_axil_rready(mac_rready),.s_axil_rvalid(mac_rvalid),.s_axil_rdata(mac_rdata),.s_axil_rresp(mac_rresp),
    .m_axil_cmac_awready(1'b1),.m_axil_cmac_wready(1'b1),.m_axil_cmac_bvalid(1'b0),.m_axil_cmac_bresp(2'b0),
    .m_axil_cmac_araddr(mon_addr),.m_axil_cmac_arready(mon_ack),.m_axil_cmac_arvalid(mon_req),
    .m_axil_cmac_rready(mon_ready),.m_axil_cmac_rvalid(mon_valid),
    .m_axil_cmac_rdata(mon_data),.m_axil_cmac_rresp(mon_resp),
    .m_axil_qsfp_awready(1'b1),.m_axil_qsfp_wready(1'b1),.m_axil_qsfp_bvalid(1'b0),.m_axil_qsfp_bresp(2'b0),
    .m_axil_qsfp_arready(1'b0),.m_axil_qsfp_rvalid(1'b0),.m_axil_qsfp_rdata(32'b0),.m_axil_qsfp_rresp(2'b0),
    .aclk(axil),.aresetn(mon_rstn));
  wire sent=mac_valid && mac_ready && mac_last;
  localparam integer MON_INT = 257;
  n6_monitor #(.ID(ID),.INTERVAL(MON_INT)) monitor (
    .mac_clk(mac),.mac_reset(!mac_rstn),.aclk(axil),.aresetn(mon_rstn),
    .aligned(1'b1),.rx_status(1'b1),.hi_ber(1'b0),.local_fault(1'b0),.remote_fault(1'b0),
    .rx_reset(1'b0),.tx_reset(1'b0),.fec_enable(1'b1),.fec_aligned(1'b1),.hi_ser(1'b0),
    .tx_underflow(1'b0),.tx_overflow(1'b0),.am(4'hf),.lane_map(8'he4),.symbol_inc(12'd0),
    .bad_fcs(3'd0),.fec_corrected(1'b0),.fec_uncorrected(1'b0),
    .rx_good(sent),.tx_packet(sent),.rx_packet(sent),.cw_inc(1'b0),
    .awready(),.wready(),.bvalid(),.bresp(),
    .awvalid(1'b0),.wvalid(1'b0),.bready(1'b1),
    .araddr(mon_addr),.arvalid(mon_req),.arready(mon_ack),.rvalid(mon_valid),
    .rdata(mon_data),.rready(mon_ready),.rresp(mon_resp));
  d8_endpoint #(.PORT(ID)) dut(
    .pcie_rxp(8'b0),.pcie_rxn(8'hff),.pcie_txp(),.pcie_txn(),
    .pcie_refclk_p(host_clk),.pcie_refclk_n(~host_clk),.pcie_rstn(rstn),
    .user_lnk_up(),.phy_ready(),.axil_aclk(axil),.axis_aclk(),.powerup_rstn(),
    .n6_host_enabled(lease),.cmac_clk(mac),.c4_mac_lease(mac_lease[3]),
    .c4_mac_sent(sent),.test_active(test_active),.cmac_mod_rstn(mod_rstn),.cmac_rst_done(mod_done),
    .m_axis_cmac_tx_tvalid(mac_valid),.m_axis_cmac_tx_tlast(mac_last),
    .m_axis_cmac_tx_tuser_err(mac_err),.m_axis_cmac_tx_tdata(mac_data),
    .m_axis_cmac_tx_tkeep(mac_keep),.m_axis_cmac_tx_tready(mac_ready),
    .s_axis_cmac_rx_tvalid(mac_valid && mac_ready),.s_axis_cmac_rx_tlast(mac_last),
    .s_axis_cmac_rx_tuser_err(mac_err),.s_axis_cmac_rx_tdata(mac_data),.s_axis_cmac_rx_tkeep(mac_keep),
    .m_axil_cmac_awvalid(),.m_axil_cmac_wvalid(),.m_axil_cmac_bready(),
    .m_axil_cmac_awaddr(),.m_axil_cmac_wdata(),
    .m_axil_cmac_awready(1'b1),.m_axil_cmac_wready(1'b1),
    .m_axil_cmac_bvalid(1'b0),.m_axil_cmac_bresp(2'b0),
    .m_axil_cmac_arvalid(mac_arvalid),.m_axil_cmac_rready(mac_rready),
    .m_axil_cmac_araddr(mac_araddr),.m_axil_cmac_arready(mac_arready),.m_axil_cmac_rvalid(mac_rvalid),
    .m_axil_cmac_rdata(mac_rdata),.m_axil_cmac_rresp(mac_rresp));
  task automatic sleep(input int ticks);
    repeat (ticks) @(negedge host_clk);
  endtask
  task automatic read_word(input logic [31:0] addr, output logic [31:0] sample);
    @(negedge host_clk);
    araddr=addr;
    arvalid=1;
    do @(posedge host_clk); while (dut.qdma_wrapper_inst.qdma_axil_arready!==1);
    @(negedge host_clk); arvalid=0;
    wait (dut.qdma_wrapper_inst.qdma_axil_rvalid===1);
    repeat (3) @(negedge host_clk);
    sample=dut.qdma_wrapper_inst.qdma_axil_rdata;
    if ($isunknown(sample) || dut.qdma_wrapper_inst.qdma_axil_rresp!==0)
      $fatal(1,"PORT %d invalid read %h at %t",ID,addr,$time);
    rready=1;
    @(negedge host_clk); rready=0;
  endtask
  task automatic check(input logic [31:0] addr, expected);
    logic [31:0] sample;
    read_word(addr,sample);
    if (sample!==expected)
      $fatal(1,"PORT %d read %h=%h expected %h at %t",ID,addr,sample,expected,$time);
  endtask
  task automatic write(input logic [31:0] addr, data,input logic [3:0] mask=15);
    @(negedge host_clk);
    awaddr=addr; wdata=data; wstrb=mask;
    fork
      begin
        if (ID) repeat(4) @(negedge host_clk);
        awvalid=1;
        do @(posedge host_clk); while (dut.qdma_wrapper_inst.qdma_axil_awready!==1);
        @(negedge host_clk); awvalid=0;
      end
      begin
        if (!ID) repeat(3) @(negedge host_clk);
        wvalid=1;
        do @(posedge host_clk); while (dut.qdma_wrapper_inst.qdma_axil_wready!==1);
        @(negedge host_clk); wvalid=0;
      end
    join
    wait (dut.qdma_wrapper_inst.qdma_axil_bvalid===1);
    repeat(2) @(negedge host_clk);
    if (dut.qdma_wrapper_inst.qdma_axil_bresp!==0) $fatal(1,"B resp");
    bready=1;
    @(negedge host_clk); bready=0;
  endtask

  task automatic boot;
    run=1;
    sleep(30); rstn=1; link=1;
    // Early MMIO has to survive the divider and AXI-Lite release delay.
    check(0,32'h12150130);
    sleep(660);
    check(0,32'h12150130); check('h5000,32'h4e364438);
    check('h500c,ID); check('h5030,1-ID); check('h5038,32'h44385334);
    check('h8000,'h4e364300 | ID); check('h803c,0);
    check('h8008,'hf183); check('h800c,'he4);
    check('h0010,'h31); check('h0008,1);
    check('h8040,'hdeadbeef); check('h1000,0);
    check('h5014,'h82); check('h5018,0);
    $display("D8 BOOT port %d %t",ID,$time);
  endtask
  task automatic start(input int seq);
    check('h5014,'h82); write('h5020,'h44384152);
    check('h5014,'h8a); write('h5024,'h4438474f);
    sleep(220);
    check('h5014,'h81); check('h5018,seq); check('h501c,2); check('h1000,1);
    $display("D8 START port %d seq %d %t",ID,seq,$time);
  endtask
  task automatic stopped(input int seq);
    sleep(300);
    check('h5014,'h82); check('h5018,seq); check('h501c,3); check('h1000,0);
    if (lease!==0) $fatal(1,"lease survived STOP");
  endtask

  integer sent_packets=0, emitted=0, received=0, completed=0, rbeat=0;
  integer marker_data=0, marker_cmpts=0, marker_replies=0;
  reg [23:0] token=0;
  wire is_marker=dut.axis_qdma_c2h_ctrl_marker;
  wire is_marker_cpl=dut.axis_qdma_cpl_ctrl_marker;
  wire [15:0] next_id=16'(completed+marker_cmpts+1);
  wire [23:0] next_token={5'b10101,next_id,3'b000};
  wire marker_valid=dut.axis_qdma_c2h_tvalid && is_marker;
  wire marker_cpl_valid=dut.axis_qdma_cpl_tvalid && is_marker_cpl;
  integer sizes[0:5000];
  function automatic [511:0] payload(input integer pkt,beat);
    payload={16{ID[0],pkt[14:0],beat[15:0]}};
  endfunction
  task automatic send(input int len);
    int words;
    words=(len+63)>>6;
    sizes[sent_packets]=len;
    for (int i=0;i<words;i++) begin
      tx_valid=1; tx_size=(i==0) ? len : 0;
      tx_data=payload(sent_packets,i); tx_last=(i==words-1);
      tx_mty=tx_last ? -len : 0;
      do @(posedge host_clk); while (dut.axis_qdma_h2c_tready!==1);
      @(negedge host_clk);
    end
    sent_packets=sent_packets+1;
    tx_valid=0;
  endtask
  task automatic flush;
    wait (completed==sent_packets && received==sent_packets && emitted==sent_packets);
    sleep(8);
  endtask

  task automatic reboot;
    run=1;
    @(negedge host_clk); rstn=0; link=0;
    tx_qid=0; tx_valid=0; rx_ready=1; cpl_ready=1;
    sleep(60);
    sent_packets=0; received=0; completed=0; emitted=0; rbeat=0;
    marker_data=0; marker_cmpts=0; marker_replies=0; token=0;
    boot();
    check('h5010,0);
  endtask

  task automatic qsts(input logic [7:0] op,input logic [63:0] data,
                      input logic [12:0] qid=0,input logic [2:0] port_id=0);
    @(negedge host_clk);
    qsts_vld=1; qsts_op=op; qsts_data=data; qsts_qid=qid; qsts_port=port_id;
    @(negedge host_clk);
    qsts_vld=0; qsts_op=0; qsts_data=0; qsts_qid=0; qsts_port=0;
  endtask

  task automatic respond;
    wait(marker_cmpts==marker_replies+1);
    if (marker_data!=marker_cmpts) $fatal(1,"P%0d missing marker payload",ID);
    qsts(0,{37'b0,token,3'b0});
    marker_replies++;
  endtask

  task automatic pending(input int seq);
    sleep(80);
    check('h5014,'h95); check('h5018,seq); check('h501c,0); check('h1000,1);
    if (!lease) $fatal(1,"P%0d lease dropped before marker response",ID);
  endtask

  task automatic reject_response(input logic [63:0] fault_mask,
                                 input logic [12:0] qid=0,input logic [2:0] port_id=0);
    reboot();
    start(1);
    send(64);flush();
    write('h5028,'h44385354);
    wait(marker_cmpts==1);
    pending(1);
    qsts(0,{37'b0,token,3'b0} ^ fault_mask,qid,port_id);
    sleep(320);
    check('h5014,'hc0);check('h5018,2);check('h501c,4);check('h5010,1);check('h1000,0);
    if (lease || marker_data!=1 || marker_cmpts!=1) $fatal(1,"bad QSTS escaped");
    // Even the correct reply after rejection cannot clear this fault.
    qsts(0,{37'b0,token,3'b0});
    sleep(80);
    check('h5014,'hc0);check('h5018,2);check('h501c,4);
    $display("D8S4_REJECT port=%0d data_xor=%h qid=%0d port_id=%0d",ID,fault_mask,qid,port_id);
  endtask

  // Compare all marker sidebands through backpressure at either interface.
  wire [589:0] data_bundle={dut.axis_qdma_c2h_tdata,dut.axis_qdma_c2h_tcrc,
      dut.axis_qdma_c2h_ctrl_ecc,dut.axis_qdma_c2h_ctrl_len,dut.axis_qdma_c2h_ctrl_qid,
      dut.axis_qdma_c2h_ctrl_port_id,dut.axis_qdma_c2h_ctrl_has_cmpt,
      dut.axis_qdma_c2h_mty,dut.axis_qdma_c2h_tlast,is_marker};
  wire [570:0] cmpt_bundle={dut.axis_qdma_cpl_tdata,dut.axis_qdma_cpl_dpar,
      dut.axis_qdma_cpl_ctrl_qid,dut.axis_qdma_cpl_size,dut.axis_qdma_cpl_ctrl_cmpt_type,
      dut.axis_qdma_cpl_ctrl_wait_pld_pkt_id,dut.axis_qdma_cpl_ctrl_port_id,is_marker_cpl,
      dut.axis_qdma_cpl_ctrl_user_trig,dut.axis_qdma_cpl_ctrl_col_idx,
      dut.axis_qdma_cpl_ctrl_err_idx,dut.axis_qdma_cpl_ctrl_no_wrb_marker};
  reg [589:0] data_hold;
  reg [570:0] cmpt_hold;
  reg stalled_data=0, stalled_cmpt=0;
  always @(posedge mac) if (sent) emitted<=emitted+1;
  always @(posedge host_clk) begin
    if (rstn && stalled_data && (marker_valid!==1 || data_hold!==data_bundle))
      $fatal(1,"P%0d unstable marker payload",ID);
    if (rstn && stalled_cmpt && (marker_cpl_valid!==1 || cmpt_hold!==cmpt_bundle))
      $fatal(1,"P%0d unstable marker CMPT",ID);
    data_hold<=data_bundle; cmpt_hold<=cmpt_bundle;
    stalled_data<=rstn && marker_valid && !rx_ready;
    stalled_cmpt<=rstn && marker_cpl_valid && !cpl_ready;
    if (marker_valid) begin
      if ($isunknown(data_bundle) || dut.axis_qdma_c2h_tlast!==1 || dut.axis_qdma_c2h_tdata!==0 ||
          dut.axis_qdma_c2h_ctrl_qid!==0 || dut.axis_qdma_c2h_ctrl_port_id!==0 ||
          dut.axis_qdma_c2h_ctrl_len!==64 || dut.axis_qdma_c2h_mty!==0 ||
          dut.axis_qdma_c2h_ctrl_has_cmpt!==1 || marker_data!=marker_replies ||
          received!=completed || rbeat || emitted!=sent_packets)
        $fatal(1,"P%0d invalid or early marker payload at %t",ID,$time);
      if (rx_ready) marker_data<=marker_data+1;
    end else if (dut.axis_qdma_c2h_tvalid && rx_ready) begin
      if (is_marker!==0 || marker_data!=marker_replies) $fatal(1,"payload after marker");
      if (dut.axis_qdma_c2h_ctrl_qid!==0 ||
          dut.axis_qdma_c2h_ctrl_len!==sizes[received] ||
          dut.axis_qdma_c2h_tlast!==((rbeat+1)*64>=sizes[received]) ||
          dut.axis_qdma_c2h_mty!==6'(dut.axis_qdma_c2h_tlast ? -sizes[received] : 0) ||
          dut.axis_qdma_c2h_tdata!==payload(received,rbeat))
        $fatal(1,"C2H port=%d frame=%d beat=%d data=%h len=%d mty=%d tlast=%b",ID,received,rbeat,dut.axis_qdma_c2h_tdata[31:0],dut.axis_qdma_c2h_ctrl_len,dut.axis_qdma_c2h_mty,dut.axis_qdma_c2h_tlast);
      if (dut.axis_qdma_c2h_tlast) begin
        received<=received+1; rbeat<=0;
      end else rbeat<=rbeat+1;
    end
    if (marker_cpl_valid) begin
      if ($isunknown(cmpt_bundle) || marker_data!=marker_cmpts+1 ||
          dut.axis_qdma_cpl_ctrl_qid!==0 || dut.axis_qdma_cpl_ctrl_port_id!==0 ||
          dut.axis_qdma_cpl_ctrl_cmpt_type!==3 || dut.axis_qdma_cpl_ctrl_no_wrb_marker!==1 ||
          dut.axis_qdma_cpl_ctrl_wait_pld_pkt_id!==next_id ||
          dut.axis_qdma_cpl_tdata!=={448'd0,next_id,16'd64,8'd0,next_token})
        $fatal(1,"P%0d marker CMPT id=%h tag=%h expected id=%h tag=%h",ID,
          dut.axis_qdma_cpl_ctrl_wait_pld_pkt_id,dut.axis_qdma_cpl_tdata[23:0],next_id,next_token);
      for (int j=0;j<16;++j) if (dut.axis_qdma_cpl_dpar[j]!==~^dut.axis_qdma_cpl_tdata[32*j+:32])
        $fatal(1,"P%0d bad completion parity",ID);
      if (cpl_ready) begin
        token<=dut.axis_qdma_cpl_tdata[23:0];
        marker_cmpts<=marker_cmpts+1;
      end
    end else if (dut.axis_qdma_cpl_tvalid && cpl_ready) begin
      if (dut.axis_qdma_cpl_ctrl_qid!==0 ||
          is_marker_cpl!==0 || dut.axis_qdma_cpl_ctrl_no_wrb_marker!==0 ||
          dut.axis_qdma_cpl_tdata[47:32]!==sizes[completed] ||
          dut.axis_qdma_cpl_ctrl_wait_pld_pkt_id!==next_id ||
          dut.axis_qdma_cpl_tdata[63:48]!==next_id)
        $fatal(1,"completion port=%d frame=%d id=%h expected=%h",ID,completed,dut.axis_qdma_cpl_ctrl_wait_pld_pkt_id,next_id);
      completed<=completed+1;
    end
    if (dut.m_axil_cmac_awvalid || dut.m_axil_cmac_wvalid) $fatal(1,"host optical write");
  end
endmodule


module d8_tb;
  reg test_active=0;
  d8_port_tb #(.ID(0)) p0(test_active);
  d8_port_tb #(.ID(1)) p1(test_active);
  initial begin
    #600000;
    $fatal(1,"timeout P0=%d/%d/%d/%d P1=%d/%d/%d/%d",p0.sent_packets,p0.emitted,p0.received,p0.completed,p1.sent_packets,p1.emitted,p1.received,p1.completed);
  end
  time a,b;
  initial begin
    p1.run=0;
    #200;
    p0.boot();
    p0.write('h5020,'h43344152);
    p0.write('h5024,'h4334474f);
    p0.write('h5020,'h44384152,4'h7);
    p0.write('h5024,'h4438474f);
    p0.check('h5010,1);p0.check('h5014,'h82);p0.check('h5018,0);
    test_active=1; p0.sleep(30);
    p0.write('h5020,'h44384152); p0.check('h5014,'ha0);
    test_active=0; p0.sleep(30);
    p0.reboot();
    p0.start(1);
    p0.send(64); p0.send(125); p0.send(1518); p0.flush();
    $display("D8 P0_ONLY %t",$time);
    fork
      begin p1.boot();p1.start(1);end
      begin repeat(90) p0.send(1518); p0.flush();end
    join
    fork
      begin
        @(negedge p0.host_clk);a=$time;
        repeat(1024) p0.send(1518);
        a=$time-a;
        p0.flush();
        $display("D8 P0 1024x1518 in %0d ns -> %0d Mb/s",a,1024*1518*64'd8000/a);
        if (a>124354) $fatal(1,"P0 AXI raw rate below 100G");
      end
      begin
        @(negedge p1.host_clk);b=$time;
        repeat(1024) p1.send(1518);
        b=$time-b;
        p1.flush();
        $display("D8 P1 1024x1518 in %0d ns -> %0d Mb/s",b,1024*1518*64'd8000/b);
        if (b>124354) $fatal(1,"P1 AXI raw rate below 100G");
      end
    join
    @(negedge p1.host_clk);
    repeat(3230) p1.send(64);
    p1.flush();
    p1.sleep(p1.MON_INT+43); p1.check('h8030,p1.emitted);p1.check('h8034,p1.emitted);
    p0.check('h8030,p0.emitted);p0.check('h8034,p0.emitted);
    $display("D8 simultaneous and modulo wrap %t",$time);
    @(negedge p0.host_clk);
    p0.cpl_ready=0; p0.send(144);
    wait (p0.dut.axis_qdma_cpl_tvalid===1);
    p0.write('h5028,'h44385354);
    p0.sleep(120);
    p0.check('h5014,'h95);
    // Stall the marker payload first, then its completion. STOP remains
    // pending while the ordinary frame or either marker channel is blocked.
    @(negedge p0.host_clk);p0.rx_ready=0;p0.cpl_ready=1;
    @(negedge p0.host_clk);p0.cpl_ready=0;
    wait(p0.marker_valid);p0.pending(1);
    if (p0.marker_data || p0.marker_cmpts) $fatal(1,"early marker");
    @(negedge p0.host_clk);p0.rx_ready=1;
    wait(p0.marker_cpl_valid);p0.pending(1);
    if (p0.marker_data!=1 || p0.marker_cmpts) $fatal(1,"early CMPT");
    @(negedge p0.host_clk);p0.cpl_ready=1;
    wait(p0.marker_cmpts==1);p0.pending(1);
    // Unrelated QSTS opcodes must never release the drain.
    p0.qsts(8'h01,{37'b0,p0.token,3'b0});p0.pending(1);
    p0.respond();p0.stopped(2);
    $display("D8S4_GATES_PASS held frame -> marker data -> marker CMPT -> unrelated opcode -> matching QSTS");
    p0.start(3);
    @(negedge p0.host_clk);
    p0.send(95); p0.flush();
    // Last frame stalls in the CMAC pipe. STOP must wait for actual TLAST.
    @(negedge p0.mac); p0.mac_ready=0;
    @(negedge p0.host_clk); p0.send(1518);
    wait (p0.mac_valid);
    p0.write('h5028,'h44385354); p0.sleep(96);
    p0.check('h5014,'h95);
    @(negedge p0.mac); p0.mac_ready=1;
    p0.respond();p0.stopped(4);
    if (p0.emitted!==p0.sent_packets || p0.received!==p0.sent_packets-1)
      $fatal(1,"STOP returned before MAC sent or forwarded RX after admission closed");
    p0.start(5);
    p0.tx_qid=11'd64;p0.tx_valid=1;p0.tx_size=64;p0.tx_last=1;
    p0.sleep(50);p0.tx_valid=0;
    p0.check('h5014,'hc0);
    if (p0.lease!==0) $fatal(1,"bad QID lease");
    p0.link=0; p0.rstn=0; p0.run=0;
    p1.check('h5014,'h81);
    p1.rx_ready=0;
    repeat(12) p1.send(125);
    p1.sleep(110);
    p1.rx_ready=1;p1.flush();
    p1.write('h5028,'h44385354);p1.respond();p1.stopped(2);
    p1.start(3);
    p1.send(1450);p1.flush();
    // The mutually exclusive optical test requests normal drain.
    test_active=1;wait(p1.marker_cmpts==2);p1.sleep(120);
    p1.check('h5014,'hb1);p1.check('h1000,1);
    p1.respond();p1.sleep(200);p1.check('h5014,'ha0);p1.check('h1000,0);
    if (p1.lease!==0) $fatal(1,"test interlock failed");
    test_active=0;p1.sleep(40);
    p1.start(4);
    $display("D8S4_QSTS_PASS P0=%d P1=%d test-drain and STOP",p0.marker_replies,p1.marker_replies);
    // A stopped QDMA can restart and leave reset without resetting its peer.
    $display("D8 STOP_PASS P0=%d P1=%d",p0.completed,p1.completed);
    fork
      begin p0.reboot();p0.start(1);p0.send(103);p0.flush();end
      begin repeat(90) p1.send(1518);p1.flush();p1.check('h5014,'h81); end
    join
    $display("D8 RESTART_PASS P0=%d P1=%d",p0.completed,p1.completed);
    // Malformed multi-beat TX must never surface at CMAC.
    @(negedge p0.host_clk);
    p0.tx_size=125;p0.tx_valid=1;p0.tx_last=0;p0.tx_data=0;
    @(negedge p0.host_clk); p0.tx_last=0;
    @(negedge p0.host_clk); p0.tx_valid=0;
    p0.sleep(130);
    p0.check('h5014,'hc0);
    if (p0.lease!==0 || p0.emitted!==1) $fatal(1,"invalid length was accepted");
    p0.write('h5028,'h44385354);p0.sleep(80);
    p0.check('h5018,2);p0.check('h501c,4);
    p1.check('h5014,'h81);
    @(negedge p1.host_clk); p1.dropping=1;p1.sleep(2);p1.dropping=0;
    p1.sleep(80);p1.check('h5014,'hc0);
    fork
      begin p0.reject_response(64'h40);p0.reject_response(0,1,0);end
      begin p1.reject_response(64'h1);p1.reject_response(0,0,1);end
    join
    $display("D8S4_NEGATIVE_PASS tag, data status, QID, port ID, late correct response");
    $display("D8_PATH_PASS P0=%d P1=%d",p0.completed,p1.completed);
    $finish;
  end
endmodule
