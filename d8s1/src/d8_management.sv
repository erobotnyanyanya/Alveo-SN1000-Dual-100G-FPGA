// No QDMA owns the CMS, configuration flash or SysMon bus. The U45N
// satellite interface has its own clock and no host-controlled reset path.
`timescale 1ns/1ps
`default_nettype none
module d8_management(
    input wire clk125,rst125,
    output wire [9:0] temperature,
    input wire [1:0] satellite_gpio,
    input wire rxd,output wire txd
);
    system_management_wiz system_management_wiz_inst (
        .vp(1'b0),.vn(1'b0),.temp_out(temperature),
        .s_axi_aclk(clk125),.s_axi_aresetn(!rst125),
        .s_axi_awaddr('0),.s_axi_awvalid(1'b0),.s_axi_wdata(32'd0),
        .s_axi_wstrb(4'h0),.s_axi_wvalid(1'b0),.s_axi_bready(1'b1),
        .s_axi_araddr('0),.s_axi_arvalid(1'b0),.s_axi_rready(1'b1));
    wire clk50_raw,clk50,locked,resetn;
    clk_wiz_50Mhz clk_wiz_cms_inst (
        .clk_in1(clk125),.resetn(!rst125),.clk_out1(clk50_raw),.locked(locked));
    BUFG clk_50mhz_bufg_inst (.I(clk50_raw),.O(clk50));
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),.RST_ACTIVE_HIGH(0))
        cms_reset (.src_arst(locked),.dest_clk(clk50),.dest_arst(resetn));
    // D8S1 diagnostic only. Local GPR1, no GPIO writes or arbitrary UART data.
    gpio_tap diagnostics(.clk(clk50),.run(resetn),.rx(rxd),.gp(satellite_gpio),.tx(txd));
endmodule
`timescale 1ns/1ps
// Passive copy of CMS's U26 satellite UART. 50 MHz / 115200, 8E1, LSB first.
module serial_sample(input wire clk, run, serial,
                     output reg valid, output reg [9:0] octet);
    (* ASYNC_REG="TRUE" *) reg [2:0] sync = 3'b111;
    always @(posedge clk) sync <= {sync[1:0], serial};
    reg [8:0] waitclks;
    reg [3:0] state;
    reg [8:0] shift;
    always @(posedge clk) begin
        valid <= 0;
        if (!run) begin
            state <= 0;
            waitclks <= 0;
            shift <= 0;
            octet <= 0;
        end else if (!state) begin
            if (!sync[2]) begin
                waitclks <= 216;
                state <= 1;
            end
        end else if (waitclks!=0) waitclks <= waitclks-1'b1;
        else begin
            waitclks <= 433;
            if (state==1) state <= sync[2] ? 0 : 2;
            else if (state<11) begin
                shift <= {sync[2],shift[8:1]};
                state <= state+1'b1;
            end else begin
                octet <= {^shift,~sync[2],shift[7:0]};
                valid <= 1;
                state <= 0;
            end
        end
    end
endmodule

`timescale 1ns/1ps
`default_nettype none
// Local selects, no arbitrary command/byte or data channel to the controller.
// UART TX is high until a complete single-word AXI request is accepted.
module query_tx(input wire clk, run, start, input wire [2:0] sel,
                output wire tx, output reg busy);
    reg [111:0] bytes;
    reg [3:0] left, pos;
    reg [8:0] waitclk;
    reg [10:0] bits;
    assign tx = busy ? bits[0] : 1'b1;
    always @(posedge clk) begin
        if (!run) begin
            busy<=0; bits<=11'h7ff; left<=0; pos<=0; waitclk<=0; bytes<=0;
        end else if (!busy) begin
            if (start && sel<=4) begin
                busy<=1; waitclk<=0; pos<=0; bits<=11'h7ff;
                left<=(sel==1 || sel==2)?14:12;
                case(sel)
                    0: bytes<=112'h7e040040742b020000fdd3da0000; // version
                    1: bytes<=112'h7e0600401a4b040200f900003fe1; // pins 0
                    2: bytes<=112'h7e0600401a4b040200f8000118f0; // pins 1
                    3: bytes<=112'h7e04004254692d0001003df90000; // CMS read pins 0
                    4: bytes<=112'h7e04004254692d0001012dd80000; // CMS read pins 1
                    default: begin bytes<=0; busy<=0; end
                endcase
            end
        end else if (waitclk!=0) waitclk<=waitclk-1'b1;
        else if (pos!=0) begin
            waitclk<=433;
            pos<=pos-1'b1;
            bits<={1'b1,bits[10:1]};
        end else if (left!=0) begin
            bits<={1'b1,^bytes[111:104],bytes[111:104],1'b0};
            bytes<={bytes[103:0],8'h00};
            waitclk<=433; pos<=10; left<=left-1'b1;
        end else busy<=0;
    end
endmodule

module gpio_tap(input wire clk, run, rx, input wire [1:0] gp, output wire tx);
    wire [31:0] awaddr, wdata, araddr;
    wire [7:0] awlen, arlen;
    wire [3:0] wstrb;
    wire awvalid, awid, wvalid, wlast, bready, arvalid, arid, rready;
    reg aheld, wheld, bid, bvalid, fail, addr_ok, data_ok;
    reg [2:0] sel;
    reg [7:0] accepted;
    reg [16:0] quiet;
    wire ready_a = !aheld && !bvalid;
    wire ready_w = !wheld && !bvalid;
    wire busy, rv, tv;
    wire [9:0] rd,td;
    serial_sample receive(.clk(clk),.run(run),.serial(rx),.valid(rv),.octet(rd));
    serial_sample observe(.clk(clk),.run(run),.serial(tx),.valid(tv),.octet(td));
    (* ASYNC_REG="TRUE" *) reg [1:0] g1=0, g2=0;
    always @(posedge clk) begin g1<=gp; g2<=g1; end
    // Trigger via a local key at 0x100 only. Power-on, idle and all reads are passive.
    wire can_send = !busy && (&quiet) && (accepted<24);
    wire start = aheld && wheld && addr_ok && data_ok && can_send;
    query_tx uart(.clk(clk),.run(run),.start(start),.sel(sel),.tx(tx),.busy(busy));
    always @(posedge clk) begin
        if (!run) begin
            aheld<=0; wheld<=0; bid<=0; bvalid<=0; fail<=0;
            addr_ok<=0; data_ok<=0; sel<=0; quiet<=0; accepted<=0;
        end else begin
            if (rv || busy || start) quiet<=0;
            else if (!(&quiet)) quiet<=quiet+1'b1;
            if (awvalid && ready_a) begin
                addr_ok<=awaddr==32'h100 && awlen==0; bid<=awid; aheld<=1;
            end
            if (wvalid && ready_w) begin
                data_ok<=wstrb==15 && wlast && wdata[31:3]==(32'h524F4100>>3) && wdata[2:0]<=4;
                sel<=wdata[2:0]; wheld<=1;
            end
            if (aheld && wheld) begin
                bvalid<=1; fail<=!start; aheld<=0; wheld<=0;
                if (start) accepted<=accepted+1'b1;
            end else if (bvalid && bready) bvalid<=0;
        end
    end
    reg [31:0] ticks;
    reg [12:0] fill;
    reg [31:0] n_rx,n_tx,errors;
    reg pend;
    reg [9:0] queued;
    wire [9:0] active=tv ? td : (pend ? queued : rd);
    wire [1:0] source=tv ? 2'b01 : 2'b10;
    wire [31:0] event_word={source,g2,active[9:8],ticks[25:8],active[7:0]};
    wire record=tv|rv|pend;
    (* ram_style="block" *) reg [31:0] logmem[0:4095];
    always @(posedge clk) begin
        if (run && record && !fill[12]) logmem[fill[11:0]]<=event_word;
    end
    always @(posedge clk) begin
        if (!run) begin
            fill<=0; n_rx<=0; n_tx<=0; errors<=0; ticks<=0; pend<=0; queued<=0;
        end else begin
            ticks<=ticks+1'b1; pend<=tv && rv;
            if (rv) begin n_rx<=n_rx+1'b1; queued<=rd; end
            if (tv) n_tx<=n_tx+1'b1;
            if (record && (|active[9:8] || fill[12])) errors<=errors+1'b1;
            if (record && !fill[12]) fill<=fill+1'b1;
        end
    end
    reg [7:0] remaining;
    reg id;
    reg [1:0] phase;
    reg [31:0] ptr,ramdata,header;
    always @(posedge clk) if (phase==1) ramdata<=logmem[ptr[13:2]];
    always @(posedge clk) begin
        if (!run) begin phase<=0; remaining<=0; ptr<=0; id<=0; header<=0; end
        else case (phase)
            0: if (arvalid) begin
                id<=arid; ptr<=araddr; remaining<=arlen; phase<=1;
            end
            1: begin
                case(ptr[7:2])
                    0: header<=32'h47505231; // GPR1
                    1: header<={19'd0,fill};
                    2: header<=n_tx;
                    3: header<=n_rx;
                    4: header<=errors;
                    5: header<={16'b0,accepted,4'b0,can_send,busy,g2};
                    6: header<=ticks;
                    7: header<=32'habcdfed0;
                    default: header<=0;
                endcase
                phase<=2;
            end
            2: if (rready) begin
                if (remaining==0) phase<=0;
                else begin ptr<=ptr+4; remaining<=remaining-1'b1; phase<=1; end
            end
            default: phase<=0;
        endcase
    end
    trace_axi history(
        .aclk(clk),.aresetn(run),
        .m_axi_awvalid(awvalid),.m_axi_awid(awid),.m_axi_awaddr(awaddr),.m_axi_awlen(awlen),
        .m_axi_awready(ready_a),.m_axi_wready(ready_w),.m_axi_wstrb(wstrb),.m_axi_wdata(wdata),
        .m_axi_wlast(wlast),.m_axi_wvalid(wvalid),.m_axi_bready(bready),
        .m_axi_bid(bid),.m_axi_bresp({fail,1'b0}),.m_axi_bvalid(bvalid),
        .m_axi_araddr(araddr),.m_axi_arid(arid),.m_axi_arlen(arlen),
        .m_axi_arvalid(arvalid),.m_axi_arready(phase==0),
        .m_axi_rid(id),.m_axi_rdata(ptr[20]?ramdata:header),.m_axi_rresp(2'b00),
        .m_axi_rlast(remaining==0),.m_axi_rvalid(phase==2),.m_axi_rready(rready)
    );
endmodule

`default_nettype wire
