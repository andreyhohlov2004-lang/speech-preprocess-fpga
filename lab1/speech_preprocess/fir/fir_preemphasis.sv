module fir_preemphasis #(
  parameter integer DATA_WIDTH = 16,
  parameter integer ALPHA_WIDTH = 16,
  parameter integer FRAC_WIDTH = ALPHA_WIDTH - 1
)(
  input  logic                          i_clk,
  input  logic                          i_srst,

  input  logic signed [DATA_WIDTH-1:0]  i_data,
  input  logic                          i_valid,
  input  logic                          i_fir_enable,
  input  logic                          i_fir_bypass,
  input  logic                          i_fir_soft_reset,
  input  logic signed [ALPHA_WIDTH-1:0] i_fir_alpha,
  output logic signed [DATA_WIDTH-1:0]  o_data,
  output logic                          o_valid,
  output logic                          o_fir_ready,
  output logic                          o_fir_busy,
  output logic                          o_fir_result_valid
);
  logic reset;

  assign reset = i_srst || i_fir_soft_reset;
  logic idle;
  logic tap_select;
  logic acc_load;
  logic acc_add;
  logic write_result;
  logic result_valid;

  assign o_fir_ready = idle && i_fir_enable && !reset;
  assign o_fir_busy = !idle && !reset;
  assign o_valid = result_valid && !reset;
  assign o_fir_result_valid = o_valid;

  logic accept_sample;

  assign accept_sample = i_valid && o_fir_ready;

  fir_mac_fsm fsm_inst (
    .i_clk          ( i_clk ),
    .i_srst         ( reset ),
    .i_start        ( accept_sample && !i_fir_bypass ),
    .o_idle         ( idle ),
    .o_tap_select   ( tap_select ),
    .o_acc_load     ( acc_load ),
    .o_acc_add      ( acc_add ),
    .o_write_result ( write_result )
  );

  fir_mac_datapath #(
    .DATA_WIDTH  ( DATA_WIDTH ),
    .ALPHA_WIDTH ( ALPHA_WIDTH ),
    .FRAC_WIDTH  ( FRAC_WIDTH )
  ) datapath_inst (
    .i_clk           ( i_clk ),
    .i_srst          ( reset ),
    .i_data          ( i_data ),
    .i_accept_sample ( accept_sample ),
    .i_bypass        ( i_fir_bypass ),
    .i_alpha         ( i_fir_alpha ),
    .i_tap_select    ( tap_select ),
    .i_acc_load      ( acc_load ),
    .i_acc_add       ( acc_add ),
    .i_write_result  ( write_result ),
    .o_data          ( o_data ),
    .o_valid         ( result_valid )
  );
endmodule
