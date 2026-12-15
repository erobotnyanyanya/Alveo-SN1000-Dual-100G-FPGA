`timescale 1ns/1ps
`default_nettype none
// Each link owns a separate epoch and both local CDC directions.
module d8_path_epoch (
    input wire axis_clk, mac_clk, lease,
    input wire axis_alive, mac_alive, accepted, emitted,
    output wire ready, empty
);
    // The controller enforces a closed interval between epochs. Readiness
    // is held low until both domains have left reset and all CDC pipelines
    // and XPM FIFO reset sequencers have had time to settle.
    wire axis_run, mac_run;
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
        axis_gate (.src_arst(lease && axis_alive),.dest_clk(axis_clk),.dest_arst(axis_run));
    xpm_cdc_async_rst #(.DEST_SYNC_FF(4),.RST_ACTIVE_HIGH(0),.INIT_SYNC_FF(1))
        mac_gate (.src_arst(lease && mac_alive),.dest_clk(mac_clk),.dest_arst(mac_run));
    reg [5:0] axis_age=0, mac_age=0;
    reg [11:0] issued=0, finished=0;
    always @(posedge axis_clk or negedge axis_run) begin
        if (!axis_run) begin axis_age<=0; issued<=0; end
        else begin
            if (!(&axis_age)) axis_age<=axis_age+1'b1;
            if (accepted) issued<=issued+1'b1;
        end
    end
    always @(posedge mac_clk or negedge mac_run) begin
        if (!mac_run) begin mac_age<=0; finished<=0; end
        else begin
            if (!(&mac_age)) mac_age<=mac_age+1'b1;
            if (emitted) finished<=finished+1'b1;
        end
    end

    // Asynchronous invalidation is observed even when mac_clk stops during
    // reset. No release without another 63 MAC clocks and an axis guard.
    reg mac_ready=0;
    always @(posedge mac_clk or negedge mac_run)
        if (!mac_run) mac_ready<=0;
        else mac_ready<=&mac_age;
    wire mac_seen;
    xpm_cdc_single #(.DEST_SYNC_FF(3),.SRC_INPUT_REG(0),.INIT_SYNC_FF(1))
        seen (.src_clk(mac_clk),.src_in(mac_ready),.dest_clk(axis_clk),.dest_out(mac_seen));
    reg path_ready=0;
    always @(posedge axis_clk) path_ready<=(&axis_age) && mac_seen;
    assign ready=path_ready;

    // At most 64 TX FIFO beats plus the short AXIS slices and CMAC FIFO
    // are in flight. It is safe to skip intermediate samples of this modulo
    // counter. A reset invalidates ready well before counting can restart.
    wire [11:0] returned;
    xpm_cdc_gray #(.WIDTH(12),.DEST_SYNC_FF(4),.INIT_SYNC_FF(1),
                   .REG_OUTPUT(1),.SIM_LOSSLESS_GRAY_CHK(0))
        feedback (.src_clk(mac_clk),.src_in_bin(finished),
                  .dest_clk(axis_clk),.dest_out_bin(returned));
    assign empty=issued==returned;
endmodule
`resetall
