// 512-bit packet switch. Each data port has its own two-beat elastic stage.
// A route changes only across a fabric reset. The third port is the Arm EP.
`timescale 1ns/1ps
`default_nettype none
// Equivalent two-slot elastic stage. Each group duplicates the two
// occupancy bits, including the local write enables and mux selects.
// Group 0 reports occupancy. The input handshake is common to all groups.
module d9_slice #(parameter integer WIDTH=593, parameter bit AXI_FULL=0)(
    input wire clk,rst,
    input wire [WIDTH-1:0] d, input wire v, output wire r,
    output wire [WIDTH-1:0] q, output wire present, input wire take
);
    localparam integer GROUP=128;
    for(genvar k=0;k<(WIDTH+GROUP-1)/GROUP;k++) begin: bank
        localparam integer LOW=k*GROUP;
        localparam integer N=(WIDTH-LOW<GROUP) ? WIDTH-LOW : GROUP;
        reg [N-1:0] front,spare;
        // Prevent equivalent-register merging across the wide datapath.
        (* DONT_TOUCH="TRUE" *) reg alive=0;
        (* DONT_TOUCH="TRUE" *) reg extra=0;
        wire push=v && !extra;
        assign q[LOW+:N]=front;
        if(k==0) begin: handshake
            // The MAC's full AXIS slice masks externally during reset.
            assign r=!extra && (AXI_FULL || !rst);
            assign present=alive && (AXI_FULL || !rst);
        end
        always @(posedge clk) begin
            if(rst) begin
                alive<=0;
                extra<=0;
                if(AXI_FULL) begin front<=0; spare<=0; end
            end else if(take || !alive) begin
                alive<=push || extra;
                extra<=0;
                if(!AXI_FULL || push || extra)
                    front<=extra ? spare : d[LOW+:N];
            end else if(push) begin
                spare<=d[LOW+:N];
                extra<=1;
            end
        end
    end
endmodule

(* keep_hierarchy="yes" *) module d9_switch(
    input wire clk,rst, input wire [1:0] mode,
    input wire [2:0] s_valid,s_last,
    input wire [2:0][511:0] s_data, input wire [2:0][63:0] s_keep,
    input wire [2:0][15:0] s_size, output wire [2:0] s_ready,
    output wire [2:0] m_valid,m_last,
    output wire [2:0][511:0] m_data, output wire [2:0][63:0] m_keep,
    output wire [2:0][15:0] m_size, input wire [2:0] m_ready
);
    localparam integer W=593;
    wire [2:0][W-1:0] head;
    wire [2:0] has,room;
    reg [2:0] pull,load;
    reg [2:0][W-1:0] payload;
    wire [2:0] allow={mode==3,mode!=0,mode!=0};
    wire [2:0] ingress_ready;
    assign s_ready=ingress_ready & allow;
    // Carry the per-frame L2 choice in the ingress buffer. Both packet
    // directions hash the same MAC pair to the same member.
    reg partial=0, member=0;
    wire target=partial ? member : ^s_data[2][95:0];
    wire [2:0] route;
    always @(posedge clk) begin
        if(rst) begin partial<=0; member<=0; end
        else if(s_valid[2] && s_ready[2]) begin
            member<=target;
            partial<=!s_last[2];
        end
    end
    for(genvar k=0;k<3;k++) begin: lanes
        d9_slice #(.WIDTH(W+1)) in_q(
            .clk(clk),.rst(rst),.d({k==2 ? target:1'b0,s_last[k],s_size[k],s_keep[k],s_data[k]}),
            .v(s_valid[k] && allow[k]),.r(ingress_ready[k]),
            .q({route[k],head[k]}),.present(has[k]),.take(pull[k]));
        d9_slice #(.WIDTH(W)) out_q(
            .clk(clk),.rst(rst),.d(payload[k]),.v(load[k]),.r(room[k]),
            .q({m_last[k],m_size[k],m_keep[k],m_data[k]}),.present(m_valid[k]),.take(m_ready[k]));
    end
    // Round robin between complete incoming frames. A bubble inside a
    // frame cannot transfer ownership to another source.
    reg locked=0,owner=0,prefer=0;
    wire select_rx=locked ? owner : (has[0] && has[1] ? prefer : has[1]);
    always @(posedge clk) begin
        if(rst) begin locked<=0; owner<=0; prefer<=0; end
        else if(load[2] && room[2]) begin
            owner<=select_rx;
            locked<=!payload[2][W-1];
            if(payload[2][W-1]) prefer<=!select_rx;
        end
    end
    always @* begin
        load=0; pull=0; payload='0;
        case(mode)
            1,2: begin
                payload[0]=mode==1 ? head[0] : head[1];
                payload[1]=mode==1 ? head[1] : head[0];
                load[1:0]=mode==1 ? has[1:0] : {has[0],has[1]};
                pull[1:0]=mode==1 ? room[1:0] : {room[0],room[1]};
            end
            3: begin
                payload[2]=select_rx ? head[1] : head[0];
                load[2]=select_rx ? has[1] : has[0];
                pull[0]=!select_rx && room[2];
                pull[1]=select_rx && room[2];
                payload[0]=head[2]; payload[1]=head[2];
                load[0]=has[2] && !route[2];
                load[1]=has[2] && route[2];
                pull[2]=route[2] ? room[1] : room[0];
            end
            default: begin end
        endcase
    end
endmodule
`default_nettype wire
