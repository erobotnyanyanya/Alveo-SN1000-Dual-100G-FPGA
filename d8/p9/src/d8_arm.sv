`timescale 1ns/1ps
`default_nettype none
module d8_arm(input wire [7:0] rxp,rxn,output wire [7:0] txp,txn,
              input wire refp,refn,perst_n);
    wire gt,refdiv,clk,ready_n,link;
    wire [15:0] tp,tn;
    assign txp=tp[7:0];
    assign txn=tn[7:0];
    IBUFDS_GTE4 arm_clkbuf (.CEB(1'b0),.I(refp),.IB(refn),.O(gt),.ODIV2(refdiv));
    wire awv,wv,br,arv,rr;
    wire [31:0] address;
    reg [31:0] rd=0;
    reg aw=0,w=0,bv=0,rv=0;
    wire awr=ready_n && !aw && !bv;
    wire wr=ready_n && !w && !bv;
    wire arr=ready_n && !rv;
    always @(posedge clk) begin
        if(!ready_n) begin aw<=0; w<=0; bv<=0; rv<=0; rd<=0; end
        else begin
            if(awv && awr) aw<=1;
            if(wv && wr) w<=1;
            if(aw && w) begin bv<=1; aw<=0; w<=0; end
            if(bv && br) bv<=0;
            if(rv && rr) rv<=0;
            if(arv && arr) begin
                rv<=1;
                case(address[23:0])
                    24'h000000: rd<=32'h12150130;
                    24'h005000: rd<=32'h4e364438;
                    24'h00500c: rd<=32'd2;
                    default: rd<=0;
                endcase
            end
        end
    end
    qdma_subsystem_qdma_wrapper #(.QDMA_ID(1)) bridge (
        .pcie_rxp({8'b0,rxp}),.pcie_rxn({8'b0,rxn}),.pcie_txp(tp),.pcie_txn(tn),
        .pcie_refclk(refdiv),.pcie_refclk_gt(gt),.pcie_rstn(perst_n),
        .soft_reset_n(1'b1),.user_lnk_up(link),.axil_aclk(clk),.aresetn(ready_n),
        .m_axil_awvalid(awv),.m_axil_awready(awr),.m_axil_wvalid(wv),.m_axil_wready(wr),
        .m_axil_bready(br),.m_axil_bvalid(bv),.m_axil_bresp(2'b10),
        .m_axil_arvalid(arv),.m_axil_araddr(address),.m_axil_arready(arr),
        .m_axil_rvalid(rv),.m_axil_rdata(rd),.m_axil_rresp(2'b00),.m_axil_rready(rr),
        .m_axis_h2c_tready(1'b0),
        .s_axis_c2h_tvalid(1'b0),
        .s_axis_c2h_tdata(512'b0),
        .s_axis_c2h_tcrc(32'b0),
        .s_axis_c2h_tlast(1'b0),
        .s_axis_c2h_ctrl_marker(1'b0),
        .s_axis_c2h_ctrl_port_id(3'b0),
        .s_axis_c2h_ctrl_ecc(7'b0),
        .s_axis_c2h_ctrl_len(16'b0),
        .s_axis_c2h_ctrl_qid(11'b0),
        .s_axis_c2h_ctrl_has_cmpt(1'b0),
        .s_axis_c2h_mty(6'b0),
        .s_axis_cpl_tvalid(1'b0),
        .s_axis_cpl_tdata(512'b0),
        .s_axis_cpl_size(2'b0),
        .s_axis_cpl_dpar(16'b0),
        .s_axis_cpl_ctrl_qid(11'b0),
        .s_axis_cpl_ctrl_cmpt_type(2'b0),
        .s_axis_cpl_ctrl_wait_pld_pkt_id(16'b0),
        .s_axis_cpl_ctrl_port_id(3'b0),
        .s_axis_cpl_ctrl_marker(1'b0),
        .s_axis_cpl_ctrl_user_trig(1'b0),
        .s_axis_cpl_ctrl_col_idx(3'b0),
        .s_axis_cpl_ctrl_err_idx(3'b0),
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
`default_nettype wire
