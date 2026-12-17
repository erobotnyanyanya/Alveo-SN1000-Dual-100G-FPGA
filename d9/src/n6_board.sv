// Independent N6D8 readout. No host, Arm or SC bus master.
`timescale 1ns/1ps
`default_nettype none
module n6_board (
    output wire [1:0] fabric_ticks, output wire fabric_qualified,
    output wire [9:0] fabric_command,
    input wire [31:0] fabric_status,input wire [255:0] counters,
    input wire s3_ready, s3_valid, s3_rx, s3_tx,
    input wire [1:0] s3_lock,
    input wire [255:0] s3_data,
    output wire s3_measure, s3_pulse, s3_guard,
    input wire sysclk_300_p, sysclk_300_n,
    input wire [1:0] tick, alive, link, arm,
    input wire [1:0] host_link, host_enable,
    output wire clk125, rst125, test_active, test_inhibit,
    input wire [9:0] temperature
);
    wire clk300, clkfb, clkfb_buf, clk125_unbuf, locked;
    IBUFDS sysclk_ibuf (.I(sysclk_300_p), .IB(sysclk_300_n), .O(clk300));
    MMCME4_BASE #(.CLKIN1_PERIOD(3.333333), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(5.0), .CLKOUT0_DIVIDE_F(12.0)) sysclk_mmcm (
        .CLKIN1(clk300), .CLKFBIN(clkfb_buf), .CLKFBOUT(clkfb),
        .CLKOUT0(clk125_unbuf), .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG fb_buf (.I(clkfb), .O(clkfb_buf));
    BUFG ctrl_buf (.I(clk125_unbuf), .O(clk125));
    taxi_sync_reset #(.N(4)) ctrl_reset (.clk(clk125), .rst(!locked), .out(rst125));

    // The single system_management_wiz uses this same 125 MHz domain.
    reg temperature_valid = 0;
    always @(posedge clk125)
        if (rst125) temperature_valid<=0; else temperature_valid<=|temperature;

    wire [1:0] tick125, alive125, link125, arm125;
    assign fabric_ticks=tick125;
    taxi_sync_signal #(.WIDTH(2),.N(3)) freq_sync (.clk(clk125),.in(tick),.out(tick125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) alive_sync (.clk(clk125),.in(alive),.out(alive125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) status_sync (.clk(clk125),.in(link),.out(link125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) arm_sync (.clk(clk125),.in(arm),.out(arm125));
    wire s3_ready125, s3_rx125, s3_tx125, reserve;
    wire [1:0] s3_lock125;
    wire [31:0] proof,elapsed_ms;
    wire [1023:0] records;
    xpm_cdc_array_single #(.WIDTH(5),.SRC_INPUT_REG(0),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
        state_sync(.src_clk(1'b0),.src_in({s3_ready,s3_rx,s3_tx,s3_lock}),
            .dest_clk(clk125),.dest_out({s3_ready125,s3_rx125,s3_tx125,s3_lock125}));
    reg reserved125=0;
    always @(posedge clk125) reserved125<=!rst125 && ((|arm125) || reserve);
    assign s3_guard=reserved125;
    reg armed125 = 1'b0;
    always @(posedge clk125) armed125 <= !rst125 && (|arm125);
    assign test_active = armed125;
    // Link and lease are independent levels from two unrelated QDMA clocks.
    // The fixture decision and its readback run even with no PCIe reference.
    wire [1:0] host_link125, host_enable125;
    taxi_sync_signal #(.WIDTH(2),.N(3)) host_link_sync (
        .clk(clk125),.in(host_link),.out(host_link125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) host_enable_sync (
        .clk(clk125),.in(host_enable),.out(host_enable125));
    wire host_present125 = (|host_link125) || (|host_enable125);
    reg abort_sticky = 1'b0, inhibit125 = 1'b1;
    always @(posedge clk125) begin
        // A conflict invalidates the entire test. No VIO or host clear.
        if (!rst125 && (|arm125) && host_present125) abort_sticky <= 1'b1;
        inhibit125 <= rst125 || host_present125 || abort_sticky || reserve;
    end
    assign test_inhibit = inhibit125;
    wire [7:0] isolation = {1'b0,abort_sticky,arm125,host_enable125,host_link125};
    wire [9:0] control_unused;
    sn1000_vio_ctrl control_vio (
        .clk(clk125), .probe_in0({16'h1003,temperature,temperature_valid,locked,alive125,link125}),
        .probe_out0(control_unused)
    );

    // Count rising edges of each MAC's tick[6] for half a second.
    // Reading both counters in one AXI burst returns the same window.
    reg [25:0] window=0;
    always @(posedge clk125)
        if (rst125 || window==26'd62499999) window<=0; else window<=window+1'b1;
    wire [31:0] hz[2];
    for (genvar p=0; p<2; p++) begin: frequency
        reg last_div=0;
        reg [22:0] edge_count=0, held=0;
        wire [22:0] next_count=edge_count+{22'd0, tick125[p] && !last_div};
        always @(posedge clk125) begin
            last_div<=tick125[p];
            if (rst125) begin edge_count<=0; held<=0; end
            else if (window==26'd62499999) begin held<=next_count; edge_count<=0; end
            else edge_count<=next_count;
        end
        assign hz[p]={1'b0,held,8'b0};
    end
    s3_ctrl experiment(.clk(clk125),.rst(rst125),.ready(s3_ready125),
        .locked((&s3_lock125) && (&link125) && !s3_rx125 && !s3_tx125),
        .busy((|host_enable125) || (|arm125) || abort_sticky),
        .rx(s3_rx125),.tx(s3_tx125),.valid(s3_valid),.sample(s3_data),
        .measure(s3_measure),.guard(reserve),.pulse(s3_pulse),
        .status(proof),.relock(elapsed_ms),.records(records));
    assign fabric_command=control_unused;
    assign fabric_qualified=locked && !rst125 && proof[3:0]==10 && !reserve &&
        !abort_sticky && (&link125) && (&s3_lock125) && !s3_rx125 && !s3_tx125 &&
        !(|host_enable125) && !(|arm125) && s3_ready125;
    board_readout monitor (.fabric_snapshot({counters,fabric_status}),.proof(proof),.elapsed_ms(elapsed_ms),.records(records),.clk(clk125),.rst(rst125),.f0(hz[0]),.f1(hz[1]),.isolation(isolation));
endmodule

module board_readout(
    input wire [287:0] fabric_snapshot,
    input wire [31:0] proof,elapsed_ms,
    input wire [1023:0] records,
    input wire clk, rst, input wire [31:0] f0,f1, input wire [7:0] isolation);
    wire awvalid, awid, wvalid, wlast, bready, arvalid, arid, rready;
    wire [31:0] araddr;
    wire [7:0] arlen;
    reg aheld=0, wheld=0, bid=0, rid=0, rvalid=0;
    reg [7:0] left=0;
    reg [31:0] addr=0, h0=0,h1=0;
    reg [7:0] isolation_held=0;
    reg [287:0] sample_q=0;
    reg [31:0] data;
    always @* begin
        case (addr)
            0:  data=32'h4e364438;
            4:  data=32'h12150130;
            8:  data={24'h443853,isolation_held};
            28: data=32'habcdfed0;
            32: data=h0;
            36: data=h1;
            40: data=32'h44394631;
            44: data=proof;
            48: data=elapsed_ms;
            52: data=60000;
            56: data=2000;
            60: data=32'habcdfed0;
            64: data=records[0+:32];
            68: data=records[32+:32];
            72: data=records[64+:32];
            76: data=records[96+:32];
            80: data=records[128+:32];
            84: data=records[160+:32];
            88: data=records[192+:32];
            92: data=records[224+:32];
            96: data=records[256+:32];
            100: data=records[288+:32];
            104: data=records[320+:32];
            108: data=records[352+:32];
            112: data=records[384+:32];
            116: data=records[416+:32];
            120: data=records[448+:32];
            124: data=records[480+:32];
            128: data=records[512+:32];
            132: data=records[544+:32];
            136: data=records[576+:32];
            140: data=records[608+:32];
            144: data=records[640+:32];
            148: data=records[672+:32];
            152: data=records[704+:32];
            156: data=records[736+:32];
            160: data=records[768+:32];
            164: data=records[800+:32];
            168: data=records[832+:32];
            172: data=records[864+:32];
            176: data=records[896+:32];
            180: data=records[928+:32];
            184: data=records[960+:32];
            188: data=records[992+:32];
            192: data=sample_q[0+:32];
            196: data=sample_q[32+:32];
            200: data=sample_q[64+:32];
            204: data=sample_q[96+:32];
            208: data=sample_q[128+:32];
            212: data=sample_q[160+:32];
            216: data=sample_q[192+:32];
            220: data=sample_q[224+:32];
            224: data=sample_q[256+:32];
            default: data=0;
        endcase
    end
    always @(posedge clk) begin
        if (rst) begin aheld<=0; wheld<=0; rvalid<=0; end
        else begin
            // Consume write requests without committing any state. SLVERR.
            if (!aheld && awvalid) begin aheld<=1; bid<=awid; end
            if (!wheld && wvalid && wlast) wheld<=1;
            if (aheld && wheld && bready) begin aheld<=0; wheld<=0; end
            if (!rvalid && arvalid) begin
                rvalid<=1; rid<=arid; addr<=araddr; left<=arlen; h0<=f0; h1<=f1; isolation_held<=isolation; sample_q<=fabric_snapshot;
            end else if (rvalid && rready) begin
                if (left==0) rvalid<=0;
                else begin addr<=addr+4; left<=left-1'b1; end
            end
        end
    end
    trace_axi history (
        .aclk(clk),.aresetn(!rst),
        .m_axi_awvalid(awvalid),.m_axi_awid(awid),.m_axi_awready(!rst && !aheld),
        .m_axi_wvalid(wvalid),.m_axi_wlast(wlast),.m_axi_wready(!rst && !wheld),
        .m_axi_bvalid(aheld && wheld),.m_axi_bid(bid),.m_axi_bresp(2'b10),.m_axi_bready(bready),
        .m_axi_arvalid(arvalid),.m_axi_arid(arid),.m_axi_arlen(arlen),.m_axi_araddr(araddr),
        .m_axi_arready(!rst && !rvalid),.m_axi_rvalid(rvalid),.m_axi_rready(rready),
        .m_axi_rid(rid),.m_axi_rdata(data),.m_axi_rresp(2'b00),.m_axi_rlast(left==0)
    );
endmodule
`resetall

// One optical experiment per configuration, no host command channel.
`timescale 1ns/1ps
`default_nettype none
module s3_ctrl #(
    parameter integer MS=125000, STABLE_MS=2000, WINDOW_MS=60000,
    START_MS=120000, LOCK_MS=15000, ACK_MS=100, QUIET_MS=2
) (
    input wire clk,rst,ready,locked,busy,rx,tx,valid,
    input wire [255:0] sample,
    output reg measure=0, guard=0, pulse=0,
    output wire [31:0] status, relock,
    output wire [1023:0] records
);
    localparam [3:0] WAIT_SC=0, STABLE=1, PRE=2, PRE_END=3, RESERVE=4,
        PULSE=5, WAIT_RX=6, RELOCK=7, POST=8, POST_END=9, DONE=10, FAIL=11;
    reg [3:0] phase=WAIT_SC, fetched=0, stretch=0;
    reg [7:0] err=0;
    reg [16:0] div=0, elapsed=0, stable=0, lock_ms=0;
    reg issued=0, rx_seen=0, tx_seen=0;
    wire tick=div==MS-1;
    assign status={8'h53,err,fetched,tx,rx,locked,ready,guard,tx_seen,rx_seen,issued,phase};
    assign relock={15'b0,lock_ms};
    for(genvar k=0;k<4;k++) begin: snapshots
        reg [255:0] held=0;
        always @(posedge clk)
            if(valid && fetched==k && phase<DONE && !rst) held<=sample;
        assign records[k*256+:256]=held;
    end
    task automatic stop_test(input [7:0] cause);
        begin phase<=FAIL; err<=cause; guard<=0; measure<=0; pulse<=0; end
    endtask
    // issued survives loss of MMCM lock. No second automatic request.
    always @(posedge clk) begin
        if(rst) begin
            phase<=issued ? FAIL : WAIT_SC;
            err<=issued ? 8'd10 : 8'd0;
            guard<=0; measure<=0; pulse<=0;
            fetched<=0; stretch<=0; div<=0; elapsed<=0; stable<=0;
            lock_ms<=0; rx_seen<=0; tx_seen<=0;
        end else if(phase<DONE) begin
            if(tick) begin div<=0; elapsed<=elapsed+1'b1; end
            else div<=div+1'b1;
            if(valid && fetched<4) fetched<=fetched+1'b1;
            if(issued && rx) rx_seen<=1;
            if(issued && tx) tx_seen<=1;
            if(!locked) stable<=0;
            else if(tick && stable<STABLE_MS) stable<=stable+1'b1;
            if(issued && tick && phase<=RELOCK && !locked) lock_ms<=elapsed+1'b1;
            // Let an issued pulse finish even if the observations change.
            if(phase!=PULSE && busy) stop_test(1);
            else if(phase!=WAIT_SC && phase!=PULSE && !ready) stop_test(2);
            else if(issued && phase!=PULSE && (tx || tx_seen)) stop_test(3);
            else if((phase==PRE || phase==PRE_END || phase==RESERVE ||
                     phase==POST || phase==POST_END) && !locked) stop_test(4);
            else if(valid && (sample[255:248]!=8'h53 || sample[235]==fetched[0] ||
                    fetched>=4 || sample[234:232]!=3'b001 || sample[247:244]!=0))
                stop_test(5);
            else case(phase)
                WAIT_SC: begin
                    stable<=0;
                    if(ready) begin phase<=STABLE; elapsed<=0; end
                    else if(elapsed>=START_MS) stop_test(6);
                end
                STABLE,RELOCK: begin
                    if(elapsed>=LOCK_MS) stop_test(7);
                    else if(locked && stable>=STABLE_MS && tick) begin
                        phase<=(phase==STABLE)?PRE:POST;
                        measure<=1; elapsed<=0; guard<=0;
                    end
                end
                PRE,POST: if(tick && elapsed==WINDOW_MS-1) begin
                    measure<=0; elapsed<=0;
                    phase<=(phase==PRE)?PRE_END:POST_END;
                end
                PRE_END,POST_END: begin
                    if(elapsed>=ACK_MS) stop_test(8);
                    else if(phase==PRE_END && fetched==2) begin
                        phase<=RESERVE; guard<=1; elapsed<=0; div<=0;
                    end else if(phase==POST_END && fetched==4) phase<=DONE;
                end
                RESERVE: if(tick && elapsed==QUIET_MS-1) begin
                    if(issued || rx || tx) stop_test(10);
                    else begin
                        phase<=PULSE; issued<=1; pulse<=1; stretch<=0;
                        elapsed<=0; stable<=0;
                    end
                end
                PULSE: begin
                    stable<=0;
                    if(&stretch) begin phase<=WAIT_RX; pulse<=0; end
                    else stretch<=stretch+1'b1;
                end
                WAIT_RX: begin
                    stable<=0;
                    if(rx_seen && !rx) begin phase<=RELOCK; lock_ms<=elapsed; end
                    else if(elapsed>=ACK_MS) stop_test(9);
                end
                default: stop_test(11);
            endcase
        end
    end
endmodule
`default_nettype wire
