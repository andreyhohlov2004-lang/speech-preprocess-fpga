module speech_power (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic signed [25:0] i_real,
  input  logic signed [25:0] i_imag,
  input  logic        [8:0]  i_index,
  input  logic               i_valid,
  input  logic               i_last,
  output logic               o_ready,
  input  logic               i_ready,
  output logic        [52:0] o_data,
  output logic        [8:0]  o_index,
  output logic               o_valid,
  output logic               o_last
);
  logic [51:0] real_squared;
  logic [51:0] imag_squared;

  assign real_squared = i_real * i_real;
  assign imag_squared = i_imag * i_imag;
  assign o_ready = !i_srst && (!o_valid || i_ready);

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      o_valid <= 1'b0;
      o_last  <= 1'b0;
    end else if( o_ready ) begin
      o_valid <= i_valid;
      if( i_valid ) begin
        o_data  <= {1'b0, real_squared} + {1'b0, imag_squared};
        o_index <= i_index;
        o_last  <= i_last;
      end
    end
  end
endmodule
