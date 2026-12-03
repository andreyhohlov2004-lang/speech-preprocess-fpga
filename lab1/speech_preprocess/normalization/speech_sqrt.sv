module speech_sqrt (
    input  wire        i_clk,
    input  wire        i_reset,
    input  wire        i_start,
    input  wire [63:0] i_value,
    output reg  [31:0] o_root,
    output reg         o_done
);
    reg [63:0] value;
    reg [33:0] remainder;
    reg [5:0] cycles;
    wire [33:0] trial = {remainder[31:0], value[63:62]};
    wire [33:0] divisor = {o_root, 2'b01};
    wire subtract = trial >= divisor;

    always @(posedge i_clk) begin
        if (i_reset) begin
            cycles <= 0;
            o_root <= 0;
            o_done <= 1'b0;
        end else begin
            o_done <= 1'b0;
            if (i_start) begin
                value     <= i_value;
                remainder <= 0;
                o_root    <= 0;
                cycles    <= 6'd32;
            end else if (cycles != 0) begin
                remainder <= subtract ? (trial - divisor) : trial;
                o_root    <= {o_root[30:0], subtract};
                value     <= {value[61:0], 2'b00};
                cycles    <= cycles - 1'b1;
                o_done    <= (cycles == 1);
            end
        end
    end
endmodule
