`timescale 1ns/1ps
module s3_case #(parameter integer TEST=0)(output reg finished=0);
    reg clk=0, mac=0, rst=1;
    always #4 clk=~clk;
    always #1.55 mac=~mac;
    reg ready=0, good=0, busy=0, rx=0, tx=0;
    wire pulse,guard,measure,valid;
    wire [31:0] status,relock;
    wire [1023:0] records;
    wire [255:0] packet;
    localparam M=128, W=11;
    s3_ctrl #(.MS(M),.STABLE_MS(2),.WINDOW_MS(W),.START_MS(25),.LOCK_MS(10),.ACK_MS(4),.QUIET_MS(2))
     ctrl(.clk(clk),.rst(rst),.ready(ready),.locked(good && !rx && !tx),.busy(busy),
        .rx(rx),.tx(tx),.valid(valid && TEST!=9),.sample(packet),
        .measure(measure),.pulse(pulse),.guard(guard),.status(status),.relock(relock),.records(records));
    wire [3:0] phase=status[3:0];
    wire fire=status[4];
    reg [31:0] corrected=0, uncorrected=0;
    reg [12:0] cycles=0;
    wire error_en=TEST!=1 && (!fire || TEST==2);
    wire corr=error_en && cycles[3:0]==0;
    wire [191:0] fec;
    wire [7:0] mapping=(TEST==10 && phase==2 && cycles[10])?8'hd9:8'hd8;
    always @(posedge mac) begin
        cycles<=cycles+1'b1;
        if(rst || rx) corrected<=0;
        else if(corr) corrected<=corrected+1'b1;
    end
    fec_observer original(.clk(mac),.rst(rst||rx),.inc({11'b0,corr}),.cw(cycles[1:0]==0),
       .mapping(mapping),.am(4'hf),.aligned(good),.hi_ser(1'b0),.data(fec));
    s3_capture s(.mac(mac),.ctrl(clk),.rst(rst),.measure(measure),.rx_rst(rx),.tx_rst(tx),
        .healthy(good && !rx && !tx),.corr_inc(corr),.unc_inc(1'b0),.sym_inc(corr),
        .corrected(corrected),.uncorrected(uncorrected),.fec(fec),.sample(packet),.valid(valid));

    integer pulses=0, width=0, windows=0, span=0, stable=0;
    reg old=0,win=0;
    always @(negedge clk) begin
        if(pulse) begin
            if(!guard || !ready || busy) $fatal(1,"unguarded pulse %d",TEST);
            if(!old) pulses=pulses+1;
            width=width+1;
        end
        if(pulses>1) $fatal(1,"double pulse %d",TEST);
        if(ready && good && !rx && !tx) stable=stable+1; else stable=0;
        if(measure) begin
            if(!win && stable<2*M) $fatal(1,"early measurement %d",TEST);
            span=span+1;
        end else if(win) begin
            if(TEST<3 && span!=W*M) $fatal(1,"wrong window %d",span);
            windows=windows+1;
            span=0;
        end
        win=measure;
        old=pulse;
    end
    initial begin
        wait(pulse);
        if(TEST!=6) begin
            repeat(7) @(negedge clk);
            rx=1; good=0;
            if(TEST==7) tx=1;
            repeat(50) @(negedge clk);
            if(TEST!=11) rx=0;
            tx=0;
            repeat(60) @(negedge clk);
            if(TEST!=8) good=1;
        end
    end
    initial begin
        if(TEST==4) begin wait(guard); repeat(12) @(negedge clk); busy=1; end
        if(TEST==5) begin wait(measure); repeat(40) @(negedge clk); good=0; end
        if(TEST==12) begin wait(measure); repeat(30) @(negedge clk); ready=0; end
    end
    integer i;
    reg [31:0] expect_err;
    initial begin
        repeat(50) @(negedge clk);
        rst=0;
        repeat(M*3) @(negedge clk);
        good=1;
        if(TEST!=3) ready=1;
        repeat(75) @(negedge clk); good=0;
        repeat(40) @(negedge clk); good=1;
        wait(phase==10 || phase==11);
        repeat(80) @(negedge clk);
        if(guard || pulse || measure) $fatal(1,"bad release");
        if(TEST<3) begin
            if(phase!=10 || status[15:12]!=4 || status[7:4]!=3 || windows!=2 || width!=16)
                $fatal(1,"FAIL success scenario %d status=%h",TEST,status);
            for(i=0;i<4;i=i+1) begin
                if(records[i*256+248+:8]!==8'h53 || records[i*256+224+:8]!==8'hd8 ||
                   records[i*256+232+:8]!==((i%2)==0 ? 8'h09:8'h01)) $fatal(1,"bad record");
                if(i%2) begin
                    expect_err=(TEST==2 || (i==1 && TEST==0));
                    if((records[i*256+192+:32]-records[(i-1)*256+192+:32])<800)
                        $fatal(1,"empty codewords");
                    if(records[i*256+240+:8]!==(expect_err?8'h0c:8'h00)) $fatal(1,"sticky");
                    if((records[i*256+:32]!=records[(i-1)*256+:32])!==expect_err[0] ||
                       (records[i*256+64+:32]!=records[(i-1)*256+64+:32])!==expect_err[0])
                        $fatal(1,"wrong FEC delta test %d",TEST);
                end
            end
            rst=1;
            repeat(10) @(negedge clk); rst=0;
            repeat(20) @(negedge clk);
            if(phase!=11 || pulses!=1) $fatal(1,"rearm");
        end else begin
            case(TEST)
                3:expect_err=6; 4:expect_err=1; 5:expect_err=4; 6,11:expect_err=9;
                7:expect_err=3; 8:expect_err=7; 9:expect_err=8; 10:expect_err=5;
                12:expect_err=2;
            endcase
            if(phase!=11 || status[23:16]!=expect_err ||
               width!=((TEST==6 || TEST==7 || TEST==8 || TEST==11)?16:0))
                $fatal(1,"FAIL negative case %d status=%h clocks=%d",TEST,status,width);
        end
        $display("CASE_OK %0d width=%0d windows=%0d",TEST,width,windows);
        finished=1;
    end
endmodule
module s3_tb;
    wire [12:0] done;
    for(genvar n=0;n<13;n++) begin: cases
        s3_case #(.TEST(n)) t(.finished(done[n]));
    end
    initial begin wait(&done); $display("D8S3_SIM_PASS"); $finish; end
    initial begin #100000; $fatal(1,"simulation timeout %h",done); end
endmodule
