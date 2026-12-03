module speech_divider (
    input  wire        i_clk,
    input  wire        i_reset,
    input  wire        i_start,
    input  wire [63:0] i_dividend,
    input  wire [31:0] i_divisor,
    output reg  [63:0] o_quotient,
    output reg         o_done
);
    reg [63:0] dividend;
    reg [31:0] divisor;
    reg [32:0] remainder;
    reg [6:0] cycles;
    wire [32:0] trial = {remainder[31:0], dividend[63]};
    wire subtract = trial >= {1'b0, divisor};

    always @(posedge i_clk) begin
        if (i_reset) begin
            cycles     <= 0;
            o_quotient <= 0;
            o_done     <= 1'b0;
        end else begin
            o_done <= 1'b0;
            if (i_start) begin
                dividend   <= i_dividend;
                divisor    <= (i_divisor == 0) ? 32'd1 : i_divisor;
                remainder  <= 0;
                o_quotient <= 0;
                cycles     <= 7'd64;
            end else if (cycles != 0) begin
                remainder  <= subtract ? (trial - {1'b0, divisor}) : trial;
                o_quotient <= {o_quotient[62:0], subtract};
                dividend   <= {dividend[62:0], 1'b0};
                cycles     <= cycles - 1'b1;
                o_done     <= (cycles == 1);
            end
        end
    end
endmodule
