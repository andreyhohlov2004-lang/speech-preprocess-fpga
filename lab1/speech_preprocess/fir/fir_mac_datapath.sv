module fir_mac_datapath #(
  parameter integer DATA_WIDTH = 16,
  parameter integer ALPHA_WIDTH = 16,
  parameter integer FRAC_WIDTH = ALPHA_WIDTH - 1
)(
  input  logic                          i_clk,
  input  logic                          i_srst,

  input  logic signed [DATA_WIDTH-1:0]  i_data,
  input  logic                          i_accept_sample,
  input  logic                          i_bypass,
  input  logic signed [ALPHA_WIDTH-1:0] i_alpha,
  input  logic                          i_tap_select,
  input  logic                          i_acc_load,
  input  logic                          i_acc_add,
  input  logic                          i_write_result,
  output logic  signed [DATA_WIDTH-1:0]  o_data,
  output logic                          o_valid
);
  localparam integer COEF_WIDTH = ALPHA_WIDTH + 1;
  localparam integer MULT_WIDTH = DATA_WIDTH + COEF_WIDTH;
  localparam integer ACC_WIDTH  = MULT_WIDTH + 1;

  localparam signed [COEF_WIDTH-1:0] COEF_ONE =
    {{(COEF_WIDTH-1){1'b0}}, 1'b1} << FRAC_WIDTH;
  localparam signed [DATA_WIDTH-1:0] OUTPUT_MAX = {1'b0, {(DATA_WIDTH-1){1'b1}}};
  localparam signed [DATA_WIDTH-1:0] OUTPUT_MIN = {1'b1, {(DATA_WIDTH-1){1'b0}}};

  logic signed [DATA_WIDTH-1:0] current_sample;
  logic signed [DATA_WIDTH-1:0] previous_sample;
  logic signed [COEF_WIDTH-1:0] alpha_latched;
  logic signed [ACC_WIDTH-1:0] accumulator;

  logic signed [DATA_WIDTH-1:0] mac_sample;
  logic signed [COEF_WIDTH-1:0] mac_coefficient;
  logic signed [MULT_WIDTH-1:0] product;
  logic signed [ACC_WIDTH-1:0] product_extended;
  logic signed [ACC_WIDTH-1:0] scaled_result;

  assign mac_sample = i_tap_select ? previous_sample : current_sample;
  assign mac_coefficient = i_tap_select ? -alpha_latched : COEF_ONE;
  assign product = mac_sample * mac_coefficient;
  assign product_extended = product;
  assign scaled_result = accumulator >>> FRAC_WIDTH;

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      current_sample  <= 0;
      previous_sample <= 0;
      alpha_latched   <= 0;
      accumulator     <= 0;
      o_data          <= 0;
      o_valid         <= 1'b0;
    end else begin
      if( i_accept_sample ) begin
        previous_sample <= current_sample;
        current_sample  <= i_data;
        alpha_latched   <= i_alpha;
      end

      // The first tap starts a new sum. The second uses accumulator feedback.
      if( i_acc_load )
        accumulator <= product_extended;
      else if( i_acc_add )
        accumulator <= accumulator + product_extended;

      o_valid <= i_write_result || (i_accept_sample && i_bypass);
      if( i_write_result ) begin
        if( scaled_result > OUTPUT_MAX )
          o_data <= OUTPUT_MAX;
        else if( scaled_result < OUTPUT_MIN )
          o_data <= OUTPUT_MIN;
        else
          o_data <= scaled_result[DATA_WIDTH-1:0];
      end else if( i_accept_sample && i_bypass ) begin
        o_data <= i_data;
      end
    end
  end
endmodule
