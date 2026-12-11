module speech_sqrt (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_start,
  input  logic        [63:0] i_value,
  output logic        [31:0] o_root,
  output logic               o_done
);
  logic [63:0] value;
  logic [33:0] remainder;
  logic [5:0] cycles;
  logic [33:0] trial;
  logic [33:0] divisor;
  logic subtract;

  assign trial = {remainder[31:0], value[63:62]};
  assign divisor = {o_root, 2'b01};
  assign subtract = trial >= divisor;

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      cycles <= 0;
      o_root <= 0;
      o_done <= 1'b0;
    end else begin
      o_done <= 1'b0;
      if( i_start ) begin
        value     <= i_value;
        remainder <= 0;
        o_root    <= 0;
        cycles    <= 6'd32;
      end else if( cycles != 0 ) begin
        remainder <= subtract ? (trial - divisor) : trial;
        o_root    <= {o_root[30:0], subtract};
        value     <= {value[61:0], 2'b00};
        cycles    <= cycles - 1'b1;
        o_done    <= (cycles == 1);
      end
    end
  end
endmodule
