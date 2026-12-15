`timescale 1ns/1ps
module tb_forward;
    bit [1:0] rx_clk=0, tx_clk=0;
    bit [1:0] rx_rst=3, tx_rst=3;
    always #1.55 rx_clk[0]=~rx_clk[0];
    always #1.57 rx_clk[1]=~rx_clk[1];
    always #1.56 tx_clk[0]=~tx_clk[0];
    always #1.54 tx_clk[1]=~tx_clk[1];
    taxi_axis_if #(.DATA_W(512), .USER_EN(1)) rx[2](), tx[2]();
    logic [511:0] in_data[2];
    logic [63:0] in_keep[2];
    bit [1:0] in_valid=0, in_last=0, in_bad=0, ready_en=3;
    wire [1:0] in_ready, underflow;
    wire [31:0] accepted[2], bad[2], overflow[2], sent[2];
    int exp_len[2][128], exp_tag[2][128];
    int byte_pos[2]='{0,0};
    int wr[2]='{0,0}, rd[2]='{0,0};
    int cycles[2]='{0,0};
    int rx_packets[2]='{0,0};
    bit stall_mode=0;
    sn1000_forward_path dut (
        .rx_clk(rx_clk), .rx_rst(rx_rst), .tx_clk(tx_clk), .tx_rst(tx_rst),
        .rx(rx), .tx(tx), .accepted_frames(accepted), .bad_frames(bad),
        .overflow_frames(overflow), .transmitted_frames(sent), .underflow(underflow)
    );
    for(genvar p=0;p<2;p++) begin: io
        assign rx[p].tdata=in_data[p];
        assign rx[p].tkeep=in_keep[p];
        assign rx[p].tvalid=in_valid[p];
        assign rx[p].tlast=in_last[p];
        assign rx[p].tuser=in_bad[p];
        assign rx[p].tstrb='1;
        assign rx[p].tid=0;
        assign rx[p].tdest=0;
        assign in_ready[p]=rx[p].tready;
        assign tx[p].tready=ready_en[p] && (!stall_mode || cycles[p]%7<4);
        always @(posedge tx_clk[p]) begin
            cycles[p] <= cycles[p]+1;
            if(!tx_rst[p]) begin
                if(underflow[p]) $fatal(1,"TX underflow port %0d",p);
                if(tx[p].tvalid && tx[p].tready) begin
                    if(tx[p].tuser) $fatal(1,"Unexpected bad TX frame");
                    for(int b=0;b<64;b++) if(tx[p].tkeep[b]) begin
                        if(rd[p]>=wr[p]) $fatal(1,"Unexpected output port %0d at %0d",p,rd[p]);
                        if(tx[p].tdata[b*8+:8] !== 8'(byte_pos[p]+exp_tag[p][rd[p]]))
                            $fatal(1,"Data mismatch port %0d frame %0d byte %0d",p,rd[p],byte_pos[p]);
                        if((byte_pos[p]==exp_len[p][rd[p]]-1) !== (tx[p].tlast && (b==63 || !tx[p].tkeep[b+1])))
                            $fatal(1,"Frame boundary mismatch port %0d frame %0d byte %0d",p,rd[p],byte_pos[p]);
                        byte_pos[p]++;
                        if(byte_pos[p]==exp_len[p][rd[p]]) begin rd[p]++;byte_pos[p]=0;end
                    end
                    if(tx[p].tlast) rx_packets[p]++;
                end
            end
        end
    end
    task automatic send_frame(input int p, input int len, input int tag, input bit mark_bad=0);
        int d;
        d=1-p;
        if(!mark_bad) begin
            exp_len[d][wr[d]]=len;
            exp_tag[d][wr[d]]=tag;
            wr[d]++;
        end
        for(int off=0;off<len;off+=64) begin
            if(p==0) @(negedge rx_clk[0]); else @(negedge rx_clk[1]);
            in_data[p]=0; in_keep[p]=0;
            for(int b=0;b<64;b++) if(off+b<len) begin
                in_data[p][8*b+:8]=8'(off+b+tag);
                in_keep[p][b]=1;
            end
            in_valid[p]=1; in_last[p]=(off+64>=len); in_bad[p]=mark_bad && in_last[p];
            do begin
                if(p==0) @(posedge rx_clk[0]); else @(posedge rx_clk[1]);
            end while(!in_ready[p]);
        end
        if(p==0) @(negedge rx_clk[0]); else @(negedge rx_clk[1]);
        in_valid[p]=0; in_last[p]=0; in_bad[p]=0;
    endtask
    task automatic drain;
        int timeout;
        timeout=0;
        while(rd[0]!=wr[0] || rd[1]!=wr[1]) begin
            #10; timeout++;
            if(timeout>50000) $fatal(1,"Timeout rd=%0d/%0d wr=%0d/%0d",rd[0],rd[1],wr[0],wr[1]);
        end
        #200;
    endtask
    task automatic reset_all;
        rx_rst=3; tx_rst=3; in_valid=0;
        #100;
        for(int p=0;p<2;p++) begin wr[p]=0;rd[p]=0;byte_pos[p]=0;rx_packets[p]=0;end
        rx_rst=0; tx_rst=0;
        #200;
    endtask
    initial begin
        #100; reset_all();
        stall_mode=1;
        fork
            begin
                send_frame(0,60,1); send_frame(0,64,2); send_frame(0,1514,3);
                send_frame(0,9214,4); send_frame(0,100,5,1); send_frame(0,100,6);
            end
            begin
                send_frame(1,100,21); send_frame(1,1514,22); send_frame(1,60,23);
                send_frame(1,9214,24); send_frame(1,65,25);
            end
        join
        drain();
        if(bad[0]!=1 || rx_packets[0]!=5 || rx_packets[1]!=5) $fatal(1,"Good/bad frame count mismatch");
        $display("PASS bidirectional frames, 60/64/65/100/1514/9214 bytes, stalls, bad-frame drop");
        reset_all(); stall_mode=0;
        // An interrupted ingress frame must never reappear after reset.
        @(negedge rx_clk[0]); in_data[0]='1;in_keep[0]='1;in_valid[0]=1;in_last[0]=0;
        repeat(4) @(negedge rx_clk[0]);
        reset_all(); send_frame(0,100,33); send_frame(1,100,44); drain();
        $display("PASS partial-frame reset and recovery");
        reset_all(); ready_en=0;
        for(int n=0;n<80;n++) send_frame(0,1500,n);
        #200;
        if(overflow[0]==0 || accepted[0]+overflow[0]!=80) $fatal(1,"Overflow accounting failed");
        // Complete frames admitted before saturation form an intact prefix.
        wr[1]=int'(accepted[0]);
        ready_en=3; drain();
        send_frame(0,1514,99); drain();
        $display("PASS saturation drops whole frames and forwarding recovers");
        $display("ALL_TESTS_PASSED");
        $finish;
    end
    initial begin #2000000; $fatal(1,"Global simulation timeout"); end
endmodule
