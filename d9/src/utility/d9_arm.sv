`timescale 1ns/1ps
`default_nettype none
module d9_arm(input wire [7:0] rxp,rxn,output wire [7:0] txp,txn,
              input wire refp,refn,perst_n,
              input wire grant_async,
              output wire axis_clk,axis_resetn,enabled,ready_for_grant,
              output wire tx_valid, output wire [511:0] tx_data,
              output wire [63:0] tx_keep, output wire tx_last,
              output wire [15:0] tx_size,input wire tx_ready,
              input wire rx_valid,input wire [511:0] rx_data,
              input wire [63:0] rx_keep,input wire rx_last,
              input wire [15:0] rx_size,output wire rx_ready);
    wire gt,refdiv,clk,ready_n,link;
    wire [15:0] tp,tn;
    assign txp=tp[7:0];
    assign txn=tn[7:0];
    IBUFDS_GTE4 arm_clkbuf (.CEB(1'b0),.I(refp),.IB(refn),.O(gt),.ODIV2(refdiv));
    wire awv,wv,br,arv,rr;
    wire [31:0] address,wa,wd,rd;
    wire awr,wr,bv,rv,arr;
    wire [1:0] bresp;
    wire fault;
    d9_arm_gate gate (
        .cfgclk(clk),.cfgrstn(ready_n),.clk(axis_clk),.resetn(axis_resetn),
        .grant_async(grant_async),.link(link),.enabled(enabled),.fault(fault),
        .ready_for_grant(ready_for_grant),
        .arv(arv),.arr(arr),.address(address),.rv(rv),.rr(rr),.rd(rd),
        .awv(awv),.awr(awr),.wa(wa),.wv(wv),.wr(wr),.wd(wd),
        .bv(bv),.br(br),.bresp(bresp));

    wire hv,hr,hl,he,hz;
    wire [511:0] hd;
    wire [10:0] hqid;
    wire [2:0] hport;
    wire [31:0] hm;
    wire [5:0] hmty;
    wire cv,cr,cl,pv,pr;
    wire [511:0] cd,pd;
    wire [31:0] crc;
    wire [6:0] ecc;
    wire [15:0] len,pid,parity;
    wire [5:0] mty;
    d9_arm_data datapath (
        .clk(axis_clk),.resetn(axis_resetn),.enabled(enabled),.fault(fault),
        .hv(hv),.hr(hr),.hl(hl),.hd(hd),.hsize(hm[15:0]),.hmty(hmty),
        .hbad(he || hz || (hqid!=0) || (hport!=0)),
        .tx_valid(tx_valid),.tx_ready(tx_ready),.tx_data(tx_data),
        .tx_keep(tx_keep),.tx_last(tx_last),.tx_size(tx_size),
        .rx_valid(rx_valid),.rx_ready(rx_ready),.rx_data(rx_data),
        .rx_keep(rx_keep),.rx_last(rx_last),.rx_size(rx_size),
        .cv(cv),.cr(cr),.cl(cl),.cd(cd),.crc(crc),.ecc(ecc),.len(len),.mty(mty),
        .pv(pv),.pr(pr),.pd(pd),.pid(pid),.parity(parity));

    qdma_subsystem_qdma_wrapper #(.QDMA_ID(1)) bridge (
        .pcie_rxp({8'b0,rxp}),.pcie_rxn({8'b0,rxn}),.pcie_txp(tp),.pcie_txn(tn),
        .pcie_refclk(refdiv),.pcie_refclk_gt(gt),.pcie_rstn(perst_n),
        .soft_reset_n(1'b1),.user_lnk_up(link),.axil_aclk(clk),.aresetn(ready_n),
        .axis_aclk(axis_clk),.c4_axis_hw_rstn(axis_resetn),
        .m_axil_awvalid(awv),.m_axil_awready(awr),.m_axil_awaddr(wa),
        .m_axil_wvalid(wv),.m_axil_wready(wr),.m_axil_wdata(wd),
        .m_axil_bready(br),.m_axil_bvalid(bv),.m_axil_bresp(bresp),
        .m_axil_arvalid(arv),.m_axil_araddr(address),.m_axil_arready(arr),
        .m_axil_rvalid(rv),.m_axil_rdata(rd),.m_axil_rresp(2'b00),.m_axil_rready(rr),
        .m_axis_h2c_tready(hr),.m_axis_h2c_tvalid(hv),.m_axis_h2c_tlast(hl),
        .m_axis_h2c_tdata(hd),.m_axis_h2c_tcrc(),
        .m_axis_h2c_tuser_mdata(hm),.m_axis_h2c_tuser_mty(hmty),
        .m_axis_h2c_tuser_port_id(hport),.m_axis_h2c_tuser_qid(hqid),
        .m_axis_h2c_tuser_err(he),.m_axis_h2c_tuser_zero_byte(hz),
        .s_axis_c2h_tvalid(cv),.s_axis_c2h_tready(cr),.s_axis_c2h_tdata(cd),
        .s_axis_c2h_tcrc(crc),.s_axis_c2h_tlast(cl),
        .s_axis_c2h_ctrl_marker(1'b0),.s_axis_c2h_ctrl_port_id(3'b0),
        .s_axis_c2h_ctrl_ecc(ecc),.s_axis_c2h_ctrl_len(len),
        .s_axis_c2h_ctrl_qid(11'b0),.s_axis_c2h_ctrl_has_cmpt(1'b1),
        .s_axis_c2h_mty(mty),
        .s_axis_cpl_tvalid(pv),.s_axis_cpl_tready(pr),.s_axis_cpl_tdata(pd),
        .s_axis_cpl_size(2'b00),.s_axis_cpl_dpar(parity),
        .s_axis_cpl_ctrl_qid(11'b0),.s_axis_cpl_ctrl_cmpt_type(2'b11),
        .s_axis_cpl_ctrl_wait_pld_pkt_id(pid),.s_axis_cpl_ctrl_port_id(3'b0),
        .s_axis_cpl_ctrl_marker(1'b0),.s_axis_cpl_ctrl_user_trig(1'b0),
        .s_axis_cpl_ctrl_col_idx(3'b0),.s_axis_cpl_ctrl_err_idx(3'b0),
        .s_axis_cpl_ctrl_no_wrb_marker(1'b0),
        .h2c_byp_out_rdy(1'b0),
        .h2c_byp_in_st_vld(1'b0),
        .h2c_byp_in_st_addr(64'b0),
        .h2c_byp_in_st_len(16'b0),
        .h2c_byp_in_st_eop(1'b0),
        .h2c_byp_in_st_sop(1'b0),
        .h2c_byp_in_st_mrkr_req(1'b0),
        .h2c_byp_in_st_port_id(3'b0),
        .h2c_byp_in_st_sdi(1'b0),
        .h2c_byp_in_st_qid(11'b0),
        .h2c_byp_in_st_error(1'b0),
        .h2c_byp_in_st_func(8'b0),
        .h2c_byp_in_st_cidx(16'b0),
        .h2c_byp_in_st_no_dma(1'b0),
        .c2h_byp_out_rdy(1'b0),
        .c2h_byp_in_st_csh_vld(1'b0),
        .c2h_byp_in_st_csh_addr(64'b0),
        .c2h_byp_in_st_csh_port_id(3'b0),
        .c2h_byp_in_st_csh_qid(11'b0),
        .c2h_byp_in_st_csh_error(1'b0),
        .c2h_byp_in_st_csh_func(8'b0),
        .c2h_byp_in_st_csh_pfch_tag(7'b0)
    );
endmodule



// One explicit lease per ARM PCIe reset. A grant is a prerequisite, not
// an automatic GO. No register value ever certifies host DMA quiescence.
module d9_arm_gate (
    input wire cfgclk,cfgrstn,clk,resetn,grant_async,link,fault,
    output reg enabled=0,ready_for_grant=0,
    input wire arv,rr,awv,wv,br,
    input wire [31:0] address,wa,wd,
    output wire arr,awr,wr,
    output reg [31:0] rd=0,
    output reg rv=0,bv=0,
    output reg [1:0] bresp=0);
    reg armed=0,kill_session=0,failed=0;
    reg [3:0] settle=0;
    reg fresh=0;
    wire grant,request,killed,live;
    wire [4:0] status;
    xpm_cdc_array_single #(.WIDTH(4),.SRC_INPUT_REG(0),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
        to_axis (.src_clk(1'b0),.src_in({grant_async,armed,kill_session,link}),
                  .dest_clk(clk),.dest_out({grant,request,killed,live}));
    xpm_cdc_array_single #(.WIDTH(5),.SRC_INPUT_REG(0),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1))
        to_regs (.src_clk(clk),.src_in({fresh,live,failed,enabled,grant}),
                  .dest_clk(cfgclk),.dest_out(status));
    // Report eligibility to the board even before it grants the MACs.
    // An active session stays eligible until it loses a prerequisite.
    wire abort_session=failed || killed || fault || (request && (!grant || !live));
    always @(posedge clk)
        ready_for_grant<=resetn && fresh && live && !abort_session;
    // The level synchronizers have no reset input. After even a short
    // hardware reset, require a new, settled observation of ARM disarmed
    // before a request can enable the stream again.
    always @(posedge clk) begin
        if (!resetn) begin enabled<=0; failed<=0; settle<=0; fresh<=0; end
        else if (!(&settle)) settle<=settle+1'b1;
        else if (!fresh) fresh<=!request && !killed;
        else if (abort_session) begin
            failed<=1;
            enabled<=0;
        end else enabled<=request && grant && live;
    end
    reg aw=0,w=0;
    reg [23:0] dest=0;
    reg [31:0] payload=0;
    assign awr=cfgrstn && !aw && !bv;
    assign wr=cfgrstn && !w && !bv;
    assign arr=cfgrstn && !rv;
    // The wrapper zero-masks missing strobes. Both keys require four bytes.
    always @(posedge cfgclk) begin
        if(!cfgrstn) begin
            aw<=0; w<=0; bv<=0; rv<=0; rd<=0; bresp<=0;
            armed<=0; kill_session<=0;
        end else begin
            if (awv && awr) begin aw<=1; dest<=wa[23:0]; end
            if (wv && wr) begin w<=1; payload<=wd; end
            if (aw && w) begin
                bv<=1; aw<=0; w<=0; bresp<=2'b10;
                if (dest==24'h005100 && payload==32'h44394152 && !armed &&
                    !kill_session && status==5'b11001) begin
                    armed<=1;
                    bresp<=0;
                end else if (dest==24'h005100 && payload==32'h44395354 && armed) begin
                    kill_session<=1;
                    bresp<=0;
                end
            end
            if (bv && br) bv<=0;
            if (rv && rr) rv<=0;
            if (arv && arr) begin
                rv<=1;
                case(address[23:0])
                    24'h000000: rd<=32'h12150130;
                    24'h005000: rd<=32'h4e364438;
                    24'h00500c: rd<=32'd2;
                    24'h005104: rd<={25'd0,status[4:3],kill_session,status[2:1],armed,status[0]};
                    24'h005108: rd<=32'h44394131;
                    default: rd<=0;
                endcase
            end
        end
    end
endmodule

// Two independent store-and-forward FIFOs. Only a fully checked frame
// becomes visible. The 64-beat ring fits >2 maximum Ethernet frames.
module d9_arm_store #(parameter bit H2C=0) (
    input wire clk,resetn,enabled,
    input wire v,last,bad,input wire [511:0] data,input wire [15:0] size,
    input wire [63:0] keep,input wire [5:0] mty,output wire ready,
    output reg fault=0,output reg ov=0,output reg [511:0] od,
    output reg ol,output reg [15:0] os,input wire take);
    reg [6:0] wr=0,commit=0,rd=0;
    reg packet=0;
    reg [15:0] length=0,left=0;
    (* ram_style="block" *) reg [528:0] bufmem [0:63];
    wire [15:0] n=packet ? length : size;
    wire [15:0] remain=packet ? left : size;
    wire [5:0] empty=6'd0-n[5:0];
    wire [63:0] mask=last ? (64'hffffffffffffffff >> empty) : 64'hffffffffffffffff;
    wire malformed=bad || (n<(H2C ? 64 : 60)) || (n>1518) ||
        (last!=(remain<=64)) || (H2C ? (last && mty!=empty) : (size!=n || keep!=mask));
    assign ready=enabled && !fault && wr!={~rd[6],rd[5:0]};
    always @(posedge clk) begin
        if (!resetn) begin
            wr<=0; commit<=0; rd<=0; packet<=0; fault<=0; ov<=0;
        end else begin
            if (v && ready) begin
                if (malformed) fault<=1;
                else begin
                    bufmem[wr[5:0]]<={last,n,data};
                    wr<=wr+1'b1;
                    packet<=!last;
                    length<=n;
                    left<=remain-16'd64;
                    if(last) commit<=wr+1'b1;
                end
            end
            if (!ov || take) begin
                ov<=rd!=commit;
                if (rd!=commit) begin
                    {ol,os,od}<=bufmem[rd[5:0]];
                    rd<=rd+1'b1;
                end
            end
        end
    end
endmodule

// The QDMA-facing C2H stage holds payload, MTY, CRC and ECC together
// under backpressure. Its independent completion queue advances only on
// a QDMA-accepted TLAST. No descriptor bypass, CIDX or DMA addressing.
module d9_arm_data(
    input wire clk,resetn,enabled,output wire fault,
    input wire hv,hl,hbad,input wire [511:0] hd,input wire [15:0] hsize,
    input wire [5:0] hmty,output wire hr,
    output wire tx_valid,output wire [511:0] tx_data,output wire [63:0] tx_keep,
    output wire tx_last,output wire [15:0] tx_size,input wire tx_ready,
    input wire rx_valid,input wire [511:0] rx_data,input wire [63:0] rx_keep,
    input wire rx_last,input wire [15:0] rx_size,output wire rx_ready,
    output reg cv=0,output reg [511:0] cd,output reg cl,output reg [15:0] len,
    output reg [5:0] mty,input wire cr,output wire [31:0] crc,output wire [6:0] ecc,
    output wire pv,output wire [511:0] pd,output wire [15:0] pid,parity,input wire pr);
    wire tx_bad,rx_bad,txv;
    wire active=enabled && !fault;
    assign fault=tx_bad || rx_bad;
    d9_arm_store #(.H2C(1)) tx_store (
        .clk(clk),.resetn(resetn),.enabled(active),.v(hv),.last(hl),.bad(hbad),.data(hd),
        .size(hsize),.keep(64'd0),.mty(hmty),.ready(hr),.fault(tx_bad),
        .ov(txv),.od(tx_data),.ol(tx_last),.os(tx_size),.take(tx_ready && active));
    assign tx_valid=txv && active;
    assign tx_keep=tx_last ? (64'hffffffffffffffff >> (6'd0-tx_size[5:0])) : 64'hffffffffffffffff;

    wire v,last,take;
    wire [511:0] data;
    wire [15:0] size;
    d9_arm_store #(.H2C(0)) rx_store (
        .clk(clk),.resetn(resetn),.enabled(active),.v(rx_valid),.last(rx_last),.bad(1'b0),
        .data(rx_data),.size(rx_size),.keep(rx_keep),.mty(6'd0),.ready(rx_ready),
        .fault(rx_bad),.ov(v),.od(data),.ol(last),.os(size),.take(take));

    (* ram_style="distributed" *) reg [31:0] completions[0:63];
    reg [6:0] put=0,pop=0;
    reg [15:0] seq=0;
    reg sending=0;
    wire [6:0] count=put-pop;
    // Reserve the CMPT slot before starting a frame. The preceding
    // registered TLAST may be accepted in the same cycle. A revoked
    // lease cannot start a new frame, including from the local FIFO.
    assign take=v && (!cv || cr) && (sending || (active && count<7'd63));
    always @(posedge clk) begin
        if(!resetn) begin
            cv<=0; put<=0; pop<=0; seq<=0; sending<=0;
        end else begin
            if(!cv || cr) cv<=take;
            if(take) begin
                cd<=data; cl<=last; len<=size;
                mty<=last ? (6'd0-size[5:0]) : 6'd0;
                sending<=!last;
            end
            if(cv && cr && cl) begin
                completions[put[5:0]]<={seq+16'd1,len};
                seq<=seq+1'b1;
                put<=put+1'b1;
            end
            if(pv && pr) pop<=pop+1'b1;
        end
    end
    crc32 payload_crc(.clk(clk),.rst(!resetn),.crc_en(take),.data_in(data),.crc_out(crc));
    qdma_subsystem_c2h_ecc meta_ecc (
        .ecc_clk(clk),.ecc_clken(take),.ecc_reset(!resetn),
        .ecc_data_in({24'd0,1'b1,16'd0,size}),.ecc_data_out(),.ecc_chkbits_out(ecc));
    assign pv=put!=pop;
    assign pd={448'd0,completions[pop[5:0]],32'd0};
    assign pid=pd[63:48];
    for(genvar j=0;j<16;j=j+1) begin: odd_parity
        assign parity[j]=~(^pd[32*j+:32]);
    end
endmodule
`default_nettype wire
