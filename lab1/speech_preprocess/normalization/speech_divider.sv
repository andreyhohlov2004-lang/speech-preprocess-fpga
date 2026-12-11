module speech_divider (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_start,
  input  logic        [63:0] i_dividend,
  input  logic        [31:0] i_divisor,
  output logic        [63:0] o_quotient,
  output logic               o_done
);
  logic [63:0] dividend;
  logic [31:0] divisor;
  logic [32:0] remainder;
  logic [6:0] cycles;
  logic [32:0] trial;
  logic subtract;

  assign trial = {remainder[31:0], dividend[63]};
  assign subtract = trial >= {1'b0, divisor};

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      cycles     <= 0;
      o_quotient <= 0;
      o_done     <= 1'b0;
    end else begin
      o_done <= 1'b0;
      if( i_start ) begin
        dividend   <= i_dividend;
        divisor    <= (i_divisor == 0) ? 32'd1 : i_divisor;
        remainder  <= 0;
        o_quotient <= 0;
        cycles     <= 7'd64;
      end else if( cycles != 0 ) begin
        remainder  <= subtract ? (trial - {1'b0, divisor}) : trial;
        o_quotient <= {o_quotient[62:0], subtract};
        dividend   <= {dividend[62:0], 1'b0};
        cycles     <= cycles - 1'b1;
        o_done     <= (cycles == 1);
      end
    end
  end
endmodule
