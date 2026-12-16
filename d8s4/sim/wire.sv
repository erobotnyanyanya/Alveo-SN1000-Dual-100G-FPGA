// Simulation-only store-and-forward link, 1 beat per frame.
// Hold every 64-byte frame until the opposite RX clock can sample it.
module peer_link(input wire tclk, valid, last, err, input wire [63:0] keep,
    input wire [511:0] payload, input wire rclk, output reg present=0,
    output reg [511:0] word);
  integer written=0, read_idx=0;
  reg [511:0] pipe[0:254];
  always @(posedge tclk) if (valid) begin
    if (written>=255 || last!==1 || err!==0 || keep!==64'hffffffffffffffff ||
        $isunknown(payload)) $fatal(1,"invalid outgoing CMAC word");
    pipe[written]<=payload;
    written<=written+1;
  end
  always @(negedge rclk) begin
    present<=0;
    if (read_idx<written) begin
      word<=pipe[read_idx];
      present<=1;
      read_idx<=read_idx+1;
    end
  end
endmodule

module d8_tb;
  reg test_active=0;
  wire [511:0] d0,d1;
  wire v0,v1;
  d8_port_tb #(.ID(0)) p0(test_active,v0,d0);
  d8_port_tb #(.ID(1)) p1(test_active,v1,d1);
  peer_link fwd(p0.mac,p0.mac_valid && p0.mac_ready,p0.mac_last,p0.mac_err,
                p0.mac_keep,p0.mac_data,p1.mac,v1,d1);
  peer_link rev(p1.mac,p1.mac_valid && p1.mac_ready,p1.mac_last,p1.mac_err,
                p1.mac_keep,p1.mac_data,p0.mac,v0,d0);
  initial begin
    #210000;
    $fatal(1,"crossed link timeout %d/%d %d/%d",p0.sent_packets,p0.completed,p1.sent_packets,p1.completed);
  end
  initial begin
    fork
      begin p0.boot(); p0.start(1); end
      begin p1.boot(); p1.start(1); end
    join
    // The first trial must finish with one and only one bidirectional frame.
    p1.rx_ready=0;
    p0.cpl_ready=0;
    fork
      begin @(negedge p0.host_clk);p0.send(64); end
      begin @(negedge p1.host_clk);p1.send(64); end
    join
    p0.sleep(140);
    if(p0.completed || p1.completed || p1.received || p0.received!=1)
      $fatal(1,"asymmetric backpressure");
    @(negedge p0.host_clk); p0.cpl_ready=1;
    p0.sleep(50);
    if(p0.completed!=1 || p1.completed || p1.received)
      $fatal(1,"unexpected cross-port dependency");
    @(negedge p1.host_clk); p1.rx_ready=1;
    fork p0.flush();p1.flush();join
    $display("D8S4_WIRE_FIRST_PASS both first frames, independent payload/completion backpressure");
    fork
      begin repeat(254) begin @(negedge p0.host_clk);p0.send(64);p0.sleep(6);end end
      begin repeat(254) begin @(negedge p1.host_clk);p1.send(64);p1.sleep(8);end end
    join
    fork p0.flush();p1.flush();join
    fork
      begin p0.write('h5028,'h44385354);p0.respond();p0.stopped(2);end
      begin p1.write('h5028,'h44385354);wait(p1.marker_cmpts==1);p1.pending(1);
        p1.sleep(3000);p1.pending(1);p1.respond();p1.stopped(2);end
    join
    if (p0.completed!=255 || p1.completed!=255 || p0.marker_cmpts!=1 || p1.marker_cmpts!=1 ||
        p0.marker_replies!=1 || p1.marker_replies!=1 || fwd.read_idx!=255 || rev.read_idx!=255 ||
        p0.token!=={5'b10101,16'd256,3'b0} || p1.token!=={5'b10101,16'd256,3'b0})
      $fatal(1,"crossed marker count");
    $fclose(p0.cp);$fclose(p1.cp);$fclose(p0.rx);$fclose(p1.rx);
    $display("D8S4_WIRE_DRAIN_PASS 255 x 64B per direction, marker id 256, staggered replies");
    $finish;
  end
endmodule
