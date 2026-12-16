`timescale 1ns/1ps
// The integrated XSim run uses the full P13 watchdog. This isolated test
// shortens it to 16 busy cycles to exercise every stalled phase.
module d8_marker_tb;
  reg clk=0, rstn=0, epoch=0, request=0, accepted=0, payload=0, completion=0;
  reg [15:0] next_id=1;
  reg qvalid=0;
  reg [7:0] opcode=0;
  reg [12:0] qid=0;
  reg [2:0] port_id=0;
  reg [63:0] data=0;
  wire inject,done,failed;
  always #2 clk=!clk;
  d8_marker #(.WATCH(4)) dut(.*);

  task automatic tick;
    @(negedge clk);
    if ($isunknown({done,failed,inject}) || (failed && (done || inject)))
      $fatal(1,"invalid outputs at %t",$time);
  endtask
  task automatic reset;
    rstn=0;epoch=0;request=0;accepted=0;payload=0;completion=0;
    qvalid=0;opcode=0;qid=0;port_id=0;data=0;
    tick();rstn=1;tick();
    if (inject || done || failed) $fatal(1,"reset");
  endtask
  task automatic issue(input logic [15:0] id,input int phase);
    next_id=id;
    data={37'd0,5'b10101,id,6'd0};
    epoch=1;request=1;tick();
    if (!inject || done || failed) $fatal(1,"expected marker");
    if (phase>=1) begin
      accepted=1;tick();accepted=0;request=0;
      if (inject || done || failed) $fatal(1,"invalid marker capture");
    end
    if (phase>=2) begin
      payload=1;tick();payload=0;
      if (inject || done || failed) $fatal(1,"invalid marker transfer");
    end
    if (phase>=3) begin
      completion=1;tick();completion=0;
      if (inject || done || failed) $fatal(1,"early STOP");
    end
  endtask
  task automatic sticky;
    qvalid=0;request=0;epoch=0;
    repeat(4) begin
      tick();
      if (!failed || done || inject) $fatal(1,"failed response did not latch");
    end
  endtask
  task automatic successful(input logic same_clock);
    qvalid=1;completion=same_clock;tick();
    qvalid=0;completion=0;#1;
    if (!done || failed) $fatal(1,"matching status did not release drain");
    repeat(4) begin
      tick();
      if (!done || inject) $fatal(1,"must keep ACK until epoch closes");
    end
    epoch=0;tick();
    if (done || failed) $fatal(1,"failed to rearm after clean close");
  endtask
  initial begin
    #5000; $fatal(1,"marker FSM test timeout");
  end
  initial begin
    reset();
    issue(16'hffff,2);successful(1);
    issue(16'h0000,3);successful(0);
    issue(16'h0001,3);opcode=2;qvalid=1;tick();qvalid=0;opcode=0;
    if (done || failed) $fatal(1,"unrelated QSTS caused transition");
    successful(0);
    // A stale status, a response before the completion, and a duplicate
    // response each poison the local state.
    reset();qvalid=1;tick();sticky();
    reset();issue(16'd5,2);qvalid=1;tick();sticky();
    reset();issue(16'd6,3);qvalid=1;tick();tick();sticky();
    for (int phase=0;phase<=3;++phase) begin
      reset();issue(16'd10,phase);
      repeat(15-phase) begin
        tick();
        if (failed || done) $fatal(1,"watchdog fired early, phase=%0d",phase);
      end
      tick();
      if (!failed) $fatal(1,"missing timeout, phase=%0d",phase);
      sticky();
    end
    $display("D8S4_FSM_PASS same-cycle QSTS, delayed QSTS, ID wrap, unexpected/early/duplicate, four timeout phases");
    $finish;
  end
endmodule
