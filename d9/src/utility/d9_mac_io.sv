`timescale 1ns/1ps
`default_nettype none
// One independent MAC. Run is the common switch-domain epoch. Leave run
// low for 128 fabric clocks between routes. Do not gate either clock.
// Both CMAC and switch sides use LSB-contiguous AXIS byte lanes.
module d9_mac_io #(parameter int PORT=0, parameter integer LOCAL_MAC=0) (
    input wire mac_clk,clk,run,
    output wire fabric_tx_valid, fabric_tx_last,
    output wire [511:0] fabric_tx_data,
    output wire [63:0] fabric_tx_keep,
    input wire fabric_tx_ready,
    input wire fabric_rx_valid,fabric_rx_last,fabric_rx_err,
    input wire [511:0] fabric_rx_data,
    input wire [63:0] fabric_rx_keep,
    output wire rx_valid,rx_last,
    output wire [511:0] rx_data,
    output wire [63:0] rx_keep,
    output wire [15:0] rx_size,
    input wire rx_ready,
    input wire tx_valid,tx_last,
    input wire [511:0] tx_data,
    input wire [63:0] tx_keep,
    input wire [15:0] tx_size,
    output wire tx_ready,drop
);
    wire mac_enable;
    generate if (LOCAL_MAC != 0) begin : local_permit
        // clk and mac_clk must be the very same clock net. Retain the original
        // one source + four destination cycles without an asynchronous crossing.
        reg [4:0] permit_q=0;
        always @(posedge mac_clk) permit_q<={permit_q[3:0],run};
        assign mac_enable=permit_q[4];
    end else begin : async_permit
        xpm_cdc_single #(.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),.SRC_INPUT_REG(1))
            permit (.src_clk(clk),.src_in(run),.dest_clk(mac_clk),.dest_out(mac_enable));
    end endgenerate

    // Keep tracking boundaries while the MAC owns its path but the
    // switch has not yet opened both ports. This guard must not itself
    // be held reset by run. Lose a packet in preference to a suffix.
    reg partial=0,admit=0;
    reg [4:0] startup=0;
    always @(posedge mac_clk) begin
        if(fabric_rx_valid) partial<=!fabric_rx_last;
        if(!mac_enable) startup<=0;
        else if(!(&startup)) startup<=startup+1'b1;
        if(!mac_enable || !(&startup)) admit<=0;
        else if(!partial || (fabric_rx_valid && fabric_rx_last)) admit<=1;
    end
    wire forward_rx=mac_enable && (&startup) && (admit || !partial);
    wire got,rx_drop,rx_err,in_ready;
    wire [511:0] in_data;
    wire [63:0] in_keep;
    wire in_last;
    wire [15:0] in_size;
    packet_adapter_rx #(.CMAC_ID(PORT),.LOCAL_MAC(LOCAL_MAC),.MIN_PKT_LEN(64),.MAX_PKT_LEN(1518),.PKT_CAP(8.0))
        ingress (.s_axis_rx_tvalid(fabric_rx_valid && forward_rx),
            .s_axis_rx_tdata(fabric_rx_data),.s_axis_rx_tkeep(fabric_rx_keep),
            .s_axis_rx_tlast(fabric_rx_last),.s_axis_rx_tuser_err(fabric_rx_err),
            .m_axis_rx_tvalid(got),.m_axis_rx_tdata(in_data),.m_axis_rx_tkeep(in_keep),
            .m_axis_rx_tlast(in_last),.m_axis_rx_tuser_size(in_size),
            .m_axis_rx_tuser_src(),.m_axis_rx_tuser_dst(),.m_axis_rx_tready(in_ready && run),
            .rx_pkt_recv(),.rx_pkt_drop(rx_drop),.rx_pkt_err(rx_err),.rx_bytes(),
            .axis_aclk(clk),.cmac_clk(mac_clk),.cmac_rstn(mac_enable));
    // Best-effort diagnostic pulse in clk domain, not a lossless counter.
    assign drop=run && (rx_drop || rx_err);
    wire rx_offer;
    d9_slice #(.WIDTH(593),.AXI_FULL(1'b1)) to_switch (
        .clk(clk),.rst(!run),.v(got && run),.r(in_ready),
        .d({in_last,in_size,in_keep,in_data}),
        .present(rx_offer),.take(rx_ready),
        .q({rx_last,rx_size,rx_keep,rx_data}));
    assign rx_valid=rx_offer && run;

    // CDC transports beats only. The *second* FIFO commits packets in
    // the MAC domain, so a stalled switch or an interrupted CDC stream
    // can never start a partial CMAC TX frame. TKEEP and TLAST already
    // encode the length on this leg. tx_size is switch metadata only.
    wire cdc_valid,cdc_ready,cdc_last,can_tx;
    wire [511:0] cdc_data;
    wire [63:0] cdc_keep;
    assign tx_ready=can_tx && run;
    generate if (LOCAL_MAC != 0) begin : local_tx
        // The switch already holds its output stable while stalled. Handshake
        // directly with the packet store, only after its reset has cleared.
        assign can_tx=cdc_ready;
        assign cdc_valid=tx_valid && run;
        assign cdc_data=tx_data;
        assign cdc_keep=tx_keep;
        assign cdc_last=tx_last;
    end else begin : async_tx
        xpm_fifo_axis #(.CLOCKING_MODE("independent_clock"),.CDC_SYNC_STAGES(3),
            .FIFO_DEPTH(64),.TDATA_WIDTH(512),.TID_WIDTH(1),.TDEST_WIDTH(1),
            .TUSER_WIDTH(1),.FIFO_MEMORY_TYPE("auto"),.PACKET_FIFO("false"))
            tx_cdc (.s_aclk(clk),.m_aclk(mac_clk),.s_aresetn(run),
                .s_axis_tvalid(tx_valid && run),.s_axis_tready(can_tx),
                .s_axis_tdata(tx_data),.s_axis_tkeep(tx_keep),.s_axis_tlast(tx_last),
                .s_axis_tstrb(64'hffffffffffffffff),.s_axis_tuser(1'b0),.s_axis_tid(1'b0),
                .s_axis_tdest(1'b0),.m_axis_tvalid(cdc_valid),.m_axis_tready(cdc_ready),
                .m_axis_tdata(cdc_data),.m_axis_tkeep(cdc_keep),.m_axis_tlast(cdc_last),
                .m_axis_tstrb(),.m_axis_tuser(),.m_axis_tid(),.m_axis_tdest(),
                .injectsbiterr_axis(1'b0),.injectdbiterr_axis(1'b0),
                .sbiterr_axis(),.dbiterr_axis(),.wr_data_count_axis(),.rd_data_count_axis(),
                .almost_full_axis(),.almost_empty_axis(),.prog_full_axis(),.prog_empty_axis());
    end endgenerate

    // The last committed packet can finish after the switch has reset.
    // All other queued data is private to this run and is discarded.
    // A hard timeout prevents a stopped CMAC retaining a partial frame
    // over the next epoch. The wrapper poisons an aborted frame at EOP.
    reg emitting=0,hold_n=0;
    reg [5:0] tail_timer=0;
    wire tail_ok=emitting && !(&tail_timer);
    wire deliver=mac_enable || tail_ok;
    always @(posedge mac_clk) begin
        if(mac_enable) tail_timer<=0;
        else if(!(&tail_timer)) tail_timer<=tail_timer+1'b1;
        hold_n<=deliver;
        if(!deliver) emitting<=0;
        else if(fabric_tx_valid && fabric_tx_ready) emitting<=!fabric_tx_last;
    end
    wire fifo_out_ready,fifo_out_valid,fifo_out_last;
    wire [511:0] fifo_out_data;
    wire [63:0] fifo_out_keep;
    // A FWFT FIFO can still bubble between the first and second reads
    // after TLAST has been accepted. Commit the actual storage instead.
    // 64 local beats cover two maximum packets (24 beats apiece).
    // rd never reaches an incomplete packet and never aliases a write.
    (* ram_style="distributed" *) reg [576:0] tx_packets[0:63];
    reg [6:0] wr=0,rd=0,committed=0;
    wire full=(wr=={!rd[6],rd[5:0]});
    assign cdc_ready=!full && mac_enable && hold_n;
    assign fifo_out_valid=(rd!=committed);
    assign {fifo_out_last,fifo_out_keep,fifo_out_data}=tx_packets[rd[5:0]];
    always @(posedge mac_clk) begin
        if(cdc_valid && cdc_ready)
            tx_packets[wr[5:0]]<={cdc_last,cdc_keep,cdc_data};
        if(!hold_n) begin
            rd<=0;
            wr<=0;
            committed<=0;
        end else begin
            if(cdc_valid && cdc_ready) begin
                wr<=wr+1'b1;
                if(cdc_last) committed<=wr+1'b1;
            end
            if(fifo_out_valid && fifo_out_ready) rd<=rd+1'b1;
        end
    end
    // TX timing: two banks, no downstream ready -> wide CE path.
    reg [1:0] tx_count=0;
    reg tx_head=0;
    reg [576:0] tx_bank0=0,tx_bank1=0;
    wire tx_offer=|tx_count;
    assign fifo_out_ready=!tx_count[1];
    wire tx_put=fifo_out_valid && fifo_out_ready;
    wire tx_take=tx_offer && fabric_tx_ready;
    // Empty: write the head itself. One occupied: write the other bank,
    // even if the head is consumed on this edge. Full: no write.
    wire tx_bank=tx_head ^ tx_count[0];
    always @(posedge mac_clk) begin
        if(!hold_n) begin
            tx_count<=0;
            tx_head<=0;
            tx_bank0<=0;
            tx_bank1<=0;
        end else begin
            if(tx_put && !tx_bank) tx_bank0<={fifo_out_last,fifo_out_keep,fifo_out_data};
            if(tx_put &&  tx_bank) tx_bank1<={fifo_out_last,fifo_out_keep,fifo_out_data};
            if(tx_put!=tx_take) tx_count<=tx_put ? tx_count+1'b1 : tx_count-1'b1;
            // On the last pop keep the old output, including data on idle.
            if(tx_take && (tx_count[1] || tx_put)) tx_head<=!tx_head;
        end
    end
    assign {fabric_tx_last,fabric_tx_keep,fabric_tx_data}=tx_head ? tx_bank1 : tx_bank0;
    assign fabric_tx_valid=tx_offer && deliver;
endmodule
`default_nettype wire
