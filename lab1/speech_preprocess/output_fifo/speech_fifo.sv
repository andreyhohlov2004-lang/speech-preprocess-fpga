// Adapted from lab_6/fifo_std.sv: synchronous peek and frame-sized release.
module speech_fifo #(
    parameter integer DATA_WIDTH = 16,
    parameter integer ADDR_WIDTH = 10
)(
    input  wire                  i_clk,
    input  wire                  i_reset,
    input  wire                  i_write,
    input  wire [DATA_WIDTH-1:0] i_data,
    input  wire                  i_peek,
    input  wire [ADDR_WIDTH-1:0] i_offset,
    input  wire                  i_release,
    input  wire [ADDR_WIDTH:0]   i_release_count,
    output reg  [DATA_WIDTH-1:0] o_data,
    output wire [ADDR_WIDTH:0]   o_level,
    output wire                  o_full
);
    localparam integer DEPTH = 1 << ADDR_WIDTH;
    localparam [ADDR_WIDTH:0] CAPACITY = {1'b1, {ADDR_WIDTH{1'b0}}};
    reg [DATA_WIDTH-1:0] memory [0:DEPTH-1];
    reg [ADDR_WIDTH:0] write_ptr;
    reg [ADDR_WIDTH:0] read_ptr;
    wire [ADDR_WIDTH-1:0] read_addr = read_ptr[ADDR_WIDTH-1:0] + i_offset;
    wire write_word = i_write && !o_full && !i_reset;
    wire peek_word = i_peek && ({1'b0, i_offset} < o_level) && !i_reset;

    assign o_level = write_ptr - read_ptr;
    assign o_full = (o_level == CAPACITY);

    always @(posedge i_clk) begin
        if (write_word)
            memory[write_ptr[ADDR_WIDTH-1:0]] <= i_data;
        if (peek_word)
            o_data <= memory[read_addr];
    end

    always @(posedge i_clk) begin
        if (i_reset) begin
            write_ptr <= 0;
            read_ptr  <= 0;
        end else begin
            if (write_word)
                write_ptr <= write_ptr + 1'b1;
            if (i_release && (i_release_count <= o_level))
                read_ptr <= read_ptr + i_release_count;
        end
    end
endmodule
