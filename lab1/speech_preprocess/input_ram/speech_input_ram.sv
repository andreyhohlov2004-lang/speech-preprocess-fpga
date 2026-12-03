// Adapted from lab_6/ram.sv: one host write port and one synchronous read port.
module speech_input_ram (
    input  wire              i_clk,
    input  wire              i_reset,
    input  wire              i_write,
    input  wire       [9:0]  i_write_addr,
    input  wire       [15:0] i_write_data,
    input  wire              i_start,
    input  wire       [9:0]  i_base,
    input  wire       [10:0] i_length,
    input  wire              i_ready,
    output reg  signed [15:0] o_data,
    output reg               o_valid,
    output wire              o_busy,
    output wire              o_done,
    output reg        [10:0] o_remaining
);
    reg [15:0] samples [0:1023];
    reg [9:0] read_addr;
    wire read_sample = o_busy && !o_valid && !i_reset;
    wire transfer = o_valid && i_ready && !i_reset;

    assign o_busy = (o_remaining != 0);
    assign o_done = transfer && (o_remaining == 11'd1);

    always @(posedge i_clk) begin
        if (i_write)
            samples[i_write_addr] <= i_write_data;
        if (read_sample)
            o_data <= samples[read_addr];
    end

    always @(posedge i_clk) begin
        if (i_reset) begin
            read_addr   <= 0;
            o_remaining <= 0;
            o_valid     <= 1'b0;
        end else if (i_start) begin
            read_addr   <= i_base;
            o_remaining <= i_length;
            o_valid     <= 1'b0;
        end else if (transfer) begin
            read_addr   <= read_addr + 1'b1;
            o_remaining <= o_remaining - 1'b1;
            o_valid     <= 1'b0;
        end else if (read_sample) begin
            o_valid <= 1'b1;
        end
    end
endmodule
