module speech_power (
    input  wire               i_clk,
    input  wire               i_reset,
    input  wire signed [25:0] i_real,
    input  wire signed [25:0] i_imag,
    input  wire        [8:0]  i_index,
    input  wire               i_valid,
    input  wire               i_last,
    output wire               o_ready,
    input  wire               i_ready,
    output reg         [52:0] o_data,
    output reg         [8:0]  o_index,
    output reg                o_valid,
    output reg                o_last
);
    wire [51:0] real_squared = i_real * i_real;
    wire [51:0] imag_squared = i_imag * i_imag;
    assign o_ready = !i_reset && (!o_valid || i_ready);

    always @(posedge i_clk) begin
        if (i_reset) begin
            o_valid <= 1'b0;
            o_last  <= 1'b0;
        end else if (o_ready) begin
            o_valid <= i_valid;
            if (i_valid) begin
                o_data  <= {1'b0, real_squared} + {1'b0, imag_squared};
                o_index <= i_index;
                o_last  <= i_last;
            end
        end
    end
endmodule
