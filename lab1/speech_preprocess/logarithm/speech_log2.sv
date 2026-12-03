module speech_log2 (
    input  wire        i_enable,
    input  wire [63:0] i_energy,
    output wire [22:0] o_data
);
    reg [7:0] log_fraction [0:255];
    initial $readmemh("logarithm/log2_fraction.mem", log_fraction);

    wire [5:0] highest_bit = leading_bit(i_energy);
    wire [63:0] aligned = i_energy << (6'd63 - highest_bit);
    wire [13:0] log_value = {highest_bit, log_fraction[aligned[62:55]]};
    wire [22:0] linear_value = (i_energy > 64'd8388607) ? 23'h7fffff : i_energy[22:0];
    assign o_data = i_enable ? {9'd0, log_value} : linear_value;

    // The first LUT entry is zero, so zero energy gives log2(max(E, 1)) = 0.
    function [5:0] leading_bit;
        input [63:0] value;
        integer position;
        begin
            leading_bit = 0;
            for (position = 0; position < 64; position = position + 1)
                if (value[position])
                    leading_bit = position[5:0];
        end
    endfunction
endmodule
