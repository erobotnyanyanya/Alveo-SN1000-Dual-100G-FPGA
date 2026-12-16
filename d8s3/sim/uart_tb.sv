`timescale 1ns/1ps
module tb;
 reg [31:0] seen[0:511];
 reg clk=0, run=0, rx=1;
 wire tx;
 always #10 clk=~clk;
 wire s3_ready;
 gpio_tap dut(.clk(clk),.run(run),.rx(rx),.gp(2'b11),.tx(tx),.s3_ready(s3_ready));
 // Compare after the nonblocking assignments of the preceding rising edge.
 reg expected_ready=0, previous_ready=0, saw_first_only=0;
 integer rises=0, stable=0;
 always @(posedge clk) begin
    expected_ready <= run && (dut.detail[23:21]==3'd3) && (&dut.detail[3:2]);
    if (run && dut.detail[3:2] == 2'b01) saw_first_only <= 1;
 end
 always @(negedge clk) begin
    if (s3_ready !== expected_ready || (s3_ready !== 1'b0 && s3_ready !== 1'b1))
        $fatal(1,"unexpected s3_ready=%b expected=%b detail=%h",s3_ready,expected_ready,dut.detail);
    if (s3_ready && !previous_ready) rises = rises+1;
    if (s3_ready) stable = stable+1;
    previous_ready = s3_ready;
 end
 // Only compress the waits; keep 434 clocks per UART bit with synthetic replies.
 defparam dut.auto_optics.MS=500;
 task send_byte(input [7:0] octet);
    integer j;
    reg [10:0] word;
    begin
        word={1'b1,^octet,octet,1'b0};
        for(j=0;j<11;j=j+1) begin
            rx=word[j]; repeat(434) @(negedge clk);
        end
    end
 endtask
 // Build replies from the public RTL predicates. No captured bytes.
 integer n,nt,nr,trial,j;
 reg [159:0] request;
 reg [7:0] reply[0:75];
 reg [7:0] pins[0:1];
 task automatic synth_reply(input integer key, input integer cage);
    integer i,v;
    reg [7:0] sum;
    reg [15:0] crc;
    begin
        nt=dut.auto_optics.s2_tx_len(key);
        request=dut.auto_optics.s2_req(key,cage);
        nr=dut.auto_optics.s2_rx_len(key);
        for(i=0;i<nr;i=i+1) begin
            v=0;
            while(v<256 && !dut.auto_optics.s2_rx_match(key,i,v)) v=v+1;
            if(v==256) $fatal(1,"no valid response byte");
            reply[i]=v;
        end
        case(key)
            1,2: reply[10]=pins[key-1];
            3,4: reply[9]=dut.auto_optics.physical(pins[key-3]);
            5: pins[cage][0]=1;
            7: pins[cage][2]=0;
            10: begin
                {reply[10],reply[11]}=16'd6400;
                {reply[14],reply[15]}=16'd33000;
            end
            11: begin
                sum=0;
                for(i=10;i<73;i=i+1) sum=sum+reply[i];
                reply[73]=sum;
            end
            14: if(trial==10) reply[10]=0; // force one ID retry
        endcase
        if(!dut.auto_optics.is_cms) begin
            sum=0;
            for(i=6;i<nr-2;i=i+1) if(i!=9) sum=sum+reply[i];
            reply[9]=~sum;
        end
        crc=0;
        for(i=0;i<nr-2;i=i+1) crc=dut.auto_optics.crc_byte(crc,reply[i]);
        {reply[nr-2],reply[nr-1]}=crc;
    end
 endtask
 initial begin
    pins[0]='h9c; pins[1]='h9c;
    repeat(10) @(negedge clk); run=1;
    dut.history.wr('h100,32'h524f4100,1);
    dut.history.wr('h100,32'h524f4107,1);
    dut.history.rd(0,14);
    if (seen[0]!==32'h47505232 || seen[7]!==32'habcdfed0 || seen[1]!==0 || tx!==1) $fatal(1,"GPR2");
    for(trial=0;trial<70;trial=trial+1) begin
        wait(dut.busy || dut.auto_optics.phase>=3 && dut.auto_optics.phase!=5);
        if(!dut.busy) $fatal(1,"early stop at %d %h %h",trial,dut.detail,dut.reason);
        synth_reply(dut.auto_optics.key,dut.auto_optics.cage);
        n=0;
        while(dut.busy) begin
            @(negedge clk);
            if (dut.tv) begin
                if(n>=nt || dut.td!=={2'b00,request[159:152]})
                    $fatal(1,"wire mismatch %d.%d %h vs %h",trial,n,dut.td,request[159:152]);
                request=request<<8; n=n+1;
            end
        end
        if(n!=nt) $fatal(1,"short TX");
        $display("TX_OK %0d step=%0d k=%0d",trial,dut.auto_optics.step,dut.auto_optics.key);
        repeat(200) @(negedge clk);
        for(j=0;j<nr;j=j+1) send_byte(reply[j]);
    end
    repeat(100000) @(negedge clk);
    dut.history.rd(0,14);
    $display("STATUS %h pins=%h counters=%h reason=%h",seen[5],seen[8],seen[11],seen[12]);
    // Initial query, two complete cage sequences, one full-length ID retry.
    if(seen[5][23:21]!==3 || seen[5][7:2]!==6'b001111 || seen[8]!==32'h9c9c9999 ||
        seen[4]!==0 || seen[1]!==(64 + 2*1114 + 33) || seen[11]!==32'h01040146 || dut.busy!==0 ||
        seen[9]===0 || seen[10]===0) $fatal(1,"end state %d",seen[1]);
    if (s3_ready !== 1'b1 || !saw_first_only || rises!=1 || stable<1000)
        $fatal(1,"s3_ready was not held after both modules passed");
    @(negedge clk); run=0;
    repeat (4) @(negedge clk);
    if (s3_ready !== 1'b0 || rises!=1) $fatal(1,"s3_ready not cleared by reset");
    $display("D8S3_UART_PASS");
    $finish;
 end
 initial begin #1300000000; $fatal(1,"timeout"); end
endmodule
