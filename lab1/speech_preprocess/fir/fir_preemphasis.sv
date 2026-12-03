module fir_preemphasis #(
    parameter integer DATA_WIDTH = 16,
    parameter integer ALPHA_WIDTH = 16,
    parameter integer FRAC_WIDTH = ALPHA_WIDTH - 1
)(
    input  wire                          i_clk,
    input  wire                          i_reset,
    input  wire signed [DATA_WIDTH-1:0]  i_data,
    input  wire                          i_valid,
    input  wire                          i_fir_enable,
    input  wire                          i_fir_bypass,
    input  wire                          i_fir_soft_reset,
    input  wire signed [ALPHA_WIDTH-1:0] i_fir_alpha,
    output wire signed [DATA_WIDTH-1:0]  o_data,
    output wire                          o_valid,
    output wire                          o_fir_ready,
    output wire                          o_fir_busy,
    output wire                          o_fir_result_valid
);
    wire reset = i_reset || i_fir_soft_reset;
    wire idle;
    wire tap_select;
    wire acc_load;
    wire acc_add;
    wire write_result;
    wire result_valid;

    assign o_fir_ready = idle && i_fir_enable && !reset;
    assign o_fir_busy = !idle && !reset;
    assign o_valid = result_valid && !reset;
    assign o_fir_result_valid = o_valid;

    wire accept_sample = i_valid && o_fir_ready;

    fir_mac_fsm fsm_inst (
        .i_clk          (i_clk),
        .i_reset        (reset),
        .i_start        (accept_sample && !i_fir_bypass),
        .o_idle         (idle),
        .o_tap_select   (tap_select),
        .o_acc_load     (acc_load),
        .o_acc_add      (acc_add),
        .o_write_result (write_result)
    );

    fir_mac_datapath #(
        .DATA_WIDTH  (DATA_WIDTH),
        .ALPHA_WIDTH (ALPHA_WIDTH),
        .FRAC_WIDTH  (FRAC_WIDTH)
    ) datapath_inst (
        .i_clk           (i_clk),
        .i_reset         (reset),
        .i_data          (i_data),
        .i_accept_sample (accept_sample),
        .i_bypass        (i_fir_bypass),
        .i_alpha         (i_fir_alpha),
        .i_tap_select    (tap_select),
        .i_acc_load      (acc_load),
        .i_acc_add       (acc_add),
        .i_write_result  (write_result),
        .o_data          (o_data),
        .o_valid         (result_valid)
    );
endmodule
