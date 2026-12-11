module speech_log2 (
  input  logic               i_enable,
  input  logic        [63:0] i_energy,
  output logic        [22:0] o_data
);
  logic [7:0] log_fraction [0:255];
  initial $readmemh("logarithm/log2_fraction.mem", log_fraction);

  logic [5:0] highest_bit;
  logic [63:0] aligned;
  logic [13:0] log_value;
  logic [22:0] linear_value;

  assign highest_bit = leading_bit(i_energy);
  assign aligned = i_energy << (6'd63 - highest_bit);
  assign log_value = {highest_bit, log_fraction[aligned[62:55]]};
  assign linear_value = (i_energy > 64'd8388607) ? 23'h7fffff : i_energy[22:0];
  assign o_data = i_enable ? {9'd0, log_value} : linear_value;

  // The first LUT entry is zero, so zero energy gives log2(max(E, 1)) = 0.
  function [5:0] leading_bit;
    input logic [63:0] value;
    integer position;
    begin
      leading_bit = 0;
      for( position = 0; position < 64; position = position + 1 )
        if( value[position] )
          leading_bit = position[5:0];
    end
  endfunction
endmodule
