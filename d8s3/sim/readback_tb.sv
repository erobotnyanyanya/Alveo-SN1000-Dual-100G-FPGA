`timescale 1ns/1ps
// Compile with the trace_axi bus model in trace_axi.sv.
// Uses synthetic counters only. This does not model the optical channel.
module tb;
    reg [31:0] seen [0:511];
    reg clk=0, mac=0, rst=1, ready=0, rx=0;
    always #4 clk=!clk;
    always #1.55 mac=!mac;
    wire busy=1'b0;
    wire [31:0] status, relock;
    wire [1023:0] records;
    wire [255:0] sample;
    wire pulse,guard,measure,valid;
    reg [31:0] corrected=32'hfffffffe, cw=32'hf000_0000, ch1=32'hfffffffc;
    reg [2:0] error_q=0;
    reg [9:0] ticks=0;
    wire inject=(ticks==100 && !status[4]);
    wire [191:0] fec={32'hf501d8d8,cw,96'b0,ch1};
    // A single isolated correction near counter wrap and an independent
    // post-reset zero. Compress the interval without changing the bus data.
    always @(posedge mac) begin
        if (rx) begin corrected<=0; ch1<=0; cw<=0; end
        else begin
            if (inject) corrected<=corrected+4;
            if (error_q[0]) ch1<=ch1+6;
            if (ticks==250) cw<=cw+32'd1171875000;
        end
        error_q<={error_q[1:0],inject};
        if (!measure) ticks<=0;
        else if(!(&ticks)) ticks<=ticks+1'b1;
    end
    s3_capture meter(.mac(mac),.ctrl(clk),.rst(rst),.measure(measure),
        .rx_rst(rx),.tx_rst(1'b0),.healthy(!rx),.corr_inc(inject),
        .unc_inc(1'b0),.sym_inc(inject),.corrected(corrected),.uncorrected(32'b0),
        .fec(fec),.sample(sample),.valid(valid));
    s3_ctrl #(.MS(128),.STABLE_MS(2),.WINDOW_MS(8),.ACK_MS(4)) ctrl(
        .clk(clk),.rst(rst),.ready(ready),.locked(!rx),.busy(busy),.rx(rx),
        .tx(1'b0),.valid(valid),.sample(sample),.measure(measure),
        .guard(guard),.pulse(pulse),.status(status),.relock(relock),.records(records));
    board_readout dut(.clk(clk),.rst(rst),.f0(32'd322265600),.f1(32'd322265600),
        .isolation(8'h03),.proof(status),.elapsed_ms(relock),.records(records));
    integer file_id,k;
    initial begin
        repeat(50) @(negedge clk); rst=0;
        repeat(60) @(negedge clk); ready=1;
        wait(pulse);
        repeat(4) @(negedge clk); rx=1;
        repeat(75) @(negedge clk); rx=0;
        wait(status[3:0]>=10);
        if(status!==32'h5300433a) $fatal(1,"state %h",status);
        dut.history.rd(0,48);
        file_id=$fopen("trial.hex","w");
        for(k=0;k<48;k=k+1) $fdisplay(file_id,"%08x",seen[k]);
        $fclose(file_id);
        dut.history.rd(0,48);
        file_id=$fopen("trial_confirm.hex","w");
        for(k=0;k<48;k=k+1) $fdisplay(file_id,"%08x",seen[k]);
        $fclose(file_id);
        $display("D8S3_READBACK_SIM_PASS"); $finish;
    end
    initial begin #100000; $fatal(1,"timeout"); end
endmodule
