`timescale 1ps/1ps
`define Q dut.qdma_wrapper_inst
module perf_tb;
  logic mac=0,rstn=0,rv=0,rl=0;
  always #1552 mac=~mac;
  logic [511:0] rd=0;
  logic [63:0] rk=0;
  wire axis,lease,tv,tl,te;
  wire [511:0] td;
  wire [63:0] tk;
  d8_endpoint dut(
    .pcie_rxp(8'd0),.pcie_rxn(8'd0),.pcie_refclk_p(1'b0),.pcie_refclk_n(1'b1),
    .pcie_rstn(rstn),.axis_aclk(axis),.cmac_clk(mac),.cmac_rst_done(rstn),
    .n6_host_enabled(lease),.c4_mac_lease(lease),.c4_mac_sent(tv && tl),.test_active(1'b0),
    .s_axis_cmac_rx_tvalid(rv),.s_axis_cmac_rx_tdata(rd),.s_axis_cmac_rx_tkeep(rk),
    .s_axis_cmac_rx_tlast(rl),.s_axis_cmac_rx_tuser_err(1'b0),
    .m_axis_cmac_tx_tvalid(tv),.m_axis_cmac_tx_tdata(td),.m_axis_cmac_tx_tkeep(tk),
    .m_axis_cmac_tx_tlast(tl),.m_axis_cmac_tx_tuser_err(te),.m_axis_cmac_tx_tready(1'b1),
    .m_axil_cmac_rvalid(1'b0),.m_axil_cmac_arready(1'b0),.m_axil_cmac_rdata(32'd0),
    .m_axil_cmac_rresp(2'd0),.m_axil_cmac_awready(1'b0),.m_axil_cmac_wready(1'b0),
    .m_axil_cmac_bvalid(1'b0),.m_axil_cmac_bresp(2'd0));

  integer n,b,nbeat,axis_cycle=0,mac_cycle=0;
  integer h_in,h_out,c_out,cpl,drops,cpl_base=0;
  integer h_first,h_last,c_first,c_last,t_first,t_last,p_first,p_last,tx_inner;
  logic measure=0, paced=0;
  integer accepted[0:30000], good, seen, first_drop, high_water;
  integer expected_beat;

  function automatic [63:0] keep_mask(input integer pos);
    keep_mask=(pos%b==b-1) ? (64'hffffffffffffffff >> ((-n)&63)) : '1;
  endfunction

  always @(posedge axis) begin
    axis_cycle++;
    if(measure) begin
      if(dut.fault || !dut.active) $fatal(1,"Lease lost during measurement");
      if(`Q.m_axis_h2c_tvalid && `Q.m_axis_h2c_tready) begin
        if(!h_in) h_first=axis_cycle;
        h_last=axis_cycle;
        h_in++;
      end
      if(`Q.s_axis_c2h_tvalid && `Q.s_axis_c2h_tready) begin
        if(!c_out) c_first=axis_cycle;
        c_last=axis_cycle;
        expected_beat=paced ? accepted[c_out/b]*b+c_out%b : c_out;
        if(`Q.s_axis_c2h_tdata !== {16{expected_beat}} ||
           `Q.s_axis_c2h_ctrl_len !== n[15:0] ||
           `Q.s_axis_c2h_tlast !== (c_out%b==b-1) ||
           `Q.s_axis_c2h_mty !== ((c_out%b==b-1) ? ((-n)&63) : 0))
          $fatal(1,"C2H mismatch n=%0d beat=%0d got=%0d",n,c_out,`Q.s_axis_c2h_tdata[31:0]);
        c_out++;
      end
      if(`Q.s_axis_cpl_tvalid && `Q.s_axis_cpl_tready) begin
        if(!cpl) p_first=axis_cycle;
        p_last=axis_cycle;
        cpl++;
        if(`Q.s_axis_cpl_tdata[47:32] !== n[15:0] ||
           `Q.s_axis_cpl_ctrl_wait_pld_pkt_id !== ((cpl_base+cpl)&65535) || cpl*b>c_out)
          $fatal(1,"CPL mismatch n=%0d count=%0d",n,cpl);
      end
    end
  end

  always @(posedge mac) begin
    mac_cycle++;
    if(measure) begin
      if(dut.adapter.rx_inst.pkt_drop) begin
        if(paced && !drops) first_drop=seen+1;
        drops++;
      end
      if(paced) begin
        if(dut.adapter.rx_inst.pkt_buf_inst.ram_data_cnt>high_water)
          high_water=dut.adapter.rx_inst.pkt_buf_inst.ram_data_cnt;
        if(dut.adapter.rx_inst.pkt_recv) begin
          accepted[good]=seen;
          good++;
        end
        if(dut.adapter.rx_inst.pkt_recv || dut.adapter.rx_inst.pkt_drop) seen++;
      end
      if(tv) begin
        if(!h_out) t_first=mac_cycle;
        t_last=mac_cycle;
        if(td !== {16{h_out}} || tk !== keep_mask(h_out) || te !== 1'b0 ||
           tl !== (h_out%b==b-1)) $fatal(1,"CMAC mismatch n=%0d beat=%0d",n,h_out);
        h_out++;
      end else if(h_out%b!=0) tx_inner++;
    end
  end

  task automatic host_source;
    integer j;
    if(n>=64) begin
      for(j=0;j<nbeat;j++) begin
        @(negedge axis);
        `Q.hv=1; `Q.hn=n; `Q.hd={16{j}}; `Q.hl=(j%b==b-1);
        do @(posedge axis); while(`Q.m_axis_h2c_tready!==1'b1);
      end
      @(negedge axis);
      `Q.hv=0;
    end
  endtask

  task automatic mac_source;
    integer j;
    for(j=0;j<nbeat;j++) begin
      @(negedge mac);
      rv=1; rd={16{j}}; rk=keep_mask(j); rl=(j%b==b-1);
    end
    @(negedge mac);
    rv=0;
  endtask

  task automatic burst(input integer bytes);
    @(negedge axis);
    n=bytes; b=(n+63)/64; nbeat=1200;
    h_in=0; h_out=0; c_out=0; cpl=0; drops=0; tx_inner=0;
    h_first=0; h_last=-1; t_first=0; t_last=-1;
    measure=1;
    fork
      host_source();
      mac_source();
    join
    repeat(600) @(negedge axis);
    measure=0;
    if(h_out!=h_in || h_in!=((n>=64)?nbeat:0) || c_out!=nbeat ||
       cpl*b!=nbeat || drops!=0 || !dut.drained || !dut.c4_path_empty ||
       h_last-h_first+1!=h_in || c_last-c_first+1!=c_out || tx_inner!=0)
      $fatal(1,"n=%0d in=%0d tx=%0d rx=%0d cpl=%0d drops=%0d",n,h_in,h_out,c_out,cpl,drops);
    cpl_base+=cpl;
    $display("PERF_BURST bytes=%0d frames=%0d h_beats=%0d h_cycles=%0d mac_tx_cycles=%0d tx_inner_idle=%0d c_beats=%0d c_cycles=%0d cpl=%0d cpl_cycles=%0d",
      n,cpl,h_in,h_last-h_first+1,t_last-t_first+1,tx_inner,c_out,c_last-c_first+1,cpl,p_last-p_first+1);
  endtask

  // One byte occupies 80 ps on a 100 Gb/s link. Fractional gap credit
  // keeps each SOP within one MAC clock of its scheduled wire time.
  task automatic wire_rate(input integer bytes, frames);
    integer frame, beat_idx, seqno, credit;
    @(negedge axis);
    n=bytes; b=(n+63)/64;
    good=0; drops=0; seen=0; first_drop=0; high_water=0;
    c_out=0; cpl=0; credit=0; paced=1; measure=1;
    @(negedge mac);
    for(frame=0;frame<frames;frame++) begin
      for(beat_idx=0;beat_idx<b;beat_idx++) begin
        seqno=frame*b+beat_idx;
        rv=1; rd={16{seqno}}; rk=keep_mask(seqno); rl=(beat_idx==b-1);
        @(negedge mac);
      end
      rv=0;
      credit+=(n+24)*80-b*3104;
      while(credit>=3104) begin
        credit-=3104;
        @(negedge mac);
      end
    end
    repeat(650) @(negedge axis);
    paced=0; measure=0;
    if(seen!=frames || good+drops!=frames || c_out!=good*b ||
       cpl!=good || !dut.drained || (n<76)!=(drops>0))
      $fatal(1,"Paced mismatch n=%0d good=%0d drops=%0d c_out=%0d cpl=%0d",n,good,drops,c_out,cpl);
    cpl_base+=cpl;
    $display("PERF_WIRE bytes=%0d sent=%0d cpl=%0d drops=%0d first_drop=%0d peak_ram_beats=%0d c_beats=%0d c_cycles=%0d",
      n,frames,cpl,drops,first_drop,high_water,c_out,c_last-c_first+1);
  endtask

  initial begin
    repeat(80) @(negedge axis);
    rstn=1;
    wait(dut.c4_ready);
    `Q.command(32'h5020,32'h44384152);
    `Q.command(32'h5024,32'h4438474f);
    wait(dut.c4_on && !dut.c4_busy);
    burst(60); burst(64); burst(65); burst(75); burst(76); burst(129); burst(1514);
    wire_rate(65,4096); wire_rate(76,4096); wire_rate(75,30000);
    // Invalid packet aborts the real endpoint. Do this last.
    @(negedge axis);
    `Q.hv=1; `Q.hn=60; `Q.hl=1;
    @(posedge axis);
    if(`Q.m_axis_h2c_tready!==1'b0 || dut.h2c_invalid!==1'b1) $fatal(1,"60 B not rejected");
    @(negedge axis);
    if(dut.active!==1'b0 || dut.fault!==1'b1 || dut.lost!==1'b1) $fatal(1,"Epoch did not abort");
    $display("PERF_H2C60 ready=0 invalid=1 lost=1 fault=1");
    $display("PERF_PASS");
    $finish;
  end
  initial #500000000 $fatal(1,"Timeout");
endmodule
`undef Q
