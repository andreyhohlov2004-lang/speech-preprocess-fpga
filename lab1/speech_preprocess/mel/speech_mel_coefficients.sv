module speech_mel_coefficients (
    input  wire        i_clk,
    input  wire        i_read,
    input  wire [9:0]  i_address,
    output wire [21:0] o_coefficient,
    input  wire        i_host_write,
    input  wire        i_host_read,
    input  wire [9:0]  i_host_address,
    input  wire [21:0] i_host_data,
    output wire [21:0] o_host_data
);
    // A triangular bank has at most two nonzero contributions per FFT bin.
    reg [23:0] coefficients [0:513];
    reg [21:0] read_word;
    wire [9:0] address = (i_host_write || i_host_read) ? i_host_address : i_address;
    initial $readmemh("mel/mel_coefficients.mem", coefficients);

    assign o_coefficient = read_word;
    assign o_host_data   = read_word;

    always @(posedge i_clk) begin
        if (i_host_write)
            coefficients[address] <= {2'd0, i_host_data};
        if (i_read || i_host_read)
            read_word <= coefficients[address][21:0];
    end
endmodule
