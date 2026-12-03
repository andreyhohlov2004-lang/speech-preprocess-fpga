module speech_window (
    input  wire               i_clk,
    input  wire               i_reset,
    input  wire signed [15:0] i_data,
    input  wire        [8:0]  i_index,
    input  wire               i_valid,
    input  wire               i_last,
    output wire               o_ready,

    input  wire               i_bypass,
    input  wire               i_saturate,
    input  wire        [8:0]  i_padding_count,
    output wire               o_coefficient_read,
    input  wire signed [15:0] i_coefficient,

    input  wire               i_ready,
    output reg  signed [15:0] o_data,
    output reg         [8:0]  o_index,
    output reg                o_valid,
    output reg                o_last
);
    localparam signed [31:0] MAX_PCM = 32'sd32767;
    localparam signed [31:0] MIN_PCM = -32'sd32768;

    reg tail_accepted;

    reg               sample_pending;
    reg signed [15:0] sample_data;
    reg        [8:0]  sample_index;
    reg               sample_bypass;
    reg               sample_saturate;
    reg               sample_last;
    reg        [8:0]  padding_left;
    reg        [8:0]  pad_index;

    wire output_slot = !o_valid || i_ready;
    wire sample_accept = i_valid && o_ready;
    wire do_padding = (i_padding_count != 0);
    wire finish_frame = o_valid && i_ready && o_last;
    wire signed [31:0] product = sample_data * i_coefficient;
    wire signed [31:0] scaled = product >>> 15;

    assign o_ready = !i_reset && !tail_accepted && (!sample_pending || output_slot);
    assign o_coefficient_read = sample_accept;

    always @(posedge i_clk) begin
        if (i_reset) begin
            o_valid        <= 1'b0;
            o_last         <= 1'b0;
            o_data         <= 0;
            o_index        <= 0;
            sample_pending <= 1'b0;
            tail_accepted  <= 1'b0;
            padding_left   <= 0;
        end else begin
            if (finish_frame)
                tail_accepted <= 1'b0;

            if (sample_accept) begin
                sample_pending  <= 1'b1;
                sample_data     <= i_data;
                sample_index    <= i_index;
                sample_bypass   <= i_bypass;
                sample_saturate <= i_saturate;
                sample_last     <= i_last && !do_padding;
                if (i_last) begin
                    tail_accepted <= 1'b1;
                    if (do_padding) begin
                        padding_left <= i_padding_count;
                        pad_index    <= i_index + 1'b1;
                    end
                end
            end else if (output_slot) begin
                sample_pending <= 1'b0;
            end

            if (output_slot) begin
                o_valid <= sample_pending || (padding_left != 0);
                o_last  <= 1'b0;
                if (sample_pending) begin
                    o_index <= sample_index;
                    o_last  <= sample_last;
                    if (sample_bypass)
                        o_data <= sample_data;
                    else if (sample_saturate && scaled > MAX_PCM)
                        o_data <= MAX_PCM[15:0];
                    else if (sample_saturate && scaled < MIN_PCM)
                        o_data <= MIN_PCM[15:0];
                    else
                        o_data <= scaled[15:0];
                end else if (padding_left != 0) begin
                    o_data       <= 0;
                    o_index      <= pad_index;
                    o_last       <= (padding_left == 1);
                    padding_left <= padding_left - 1'b1;
                    pad_index    <= pad_index + 1'b1;
                end
            end
        end
    end
endmodule
