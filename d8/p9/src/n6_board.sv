// Independent N6D8 readout. No host, Arm or SC bus master.
`timescale 1ns/1ps
`default_nettype none
module n6_board (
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
    taxi_sync_signal #(.WIDTH(2),.N(3)) freq_sync (.clk(clk125),.in(tick),.out(tick125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) alive_sync (.clk(clk125),.in(alive),.out(alive125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) status_sync (.clk(clk125),.in(link),.out(link125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) arm_sync (.clk(clk125),.in(arm),.out(arm125));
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
        inhibit125 <= rst125 || host_present125 || abort_sticky;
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
    board_readout monitor (.clk(clk125),.rst(rst125),.f0(hz[0]),.f1(hz[1]),.isolation(isolation));
endmodule

module board_readout(input wire clk, rst, input wire [31:0] f0,f1, input wire [7:0] isolation);
    wire awvalid, awid, wvalid, wlast, bready, arvalid, arid, rready;
    wire [31:0] araddr;
    wire [7:0] arlen;
    reg aheld=0, wheld=0, bid=0, rid=0, rvalid=0;
    reg [7:0] left=0;
    reg [31:0] addr=0, h0=0,h1=0;
    reg [7:0] isolation_held=0;
    reg [31:0] data;
    always @* begin
        case (addr)
            0:  data=32'h4e364438;
            4:  data=32'h12150130;
            8:  data={24'h443853,isolation_held};
            28: data=32'habcdfed0;
            32: data=h0;
            36: data=h1;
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
                rvalid<=1; rid<=arid; addr<=araddr; left<=arlen; h0<=f0; h1<=f1; isolation_held<=isolation;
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
