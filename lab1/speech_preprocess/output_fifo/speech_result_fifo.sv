module speech_result_fifo (
    input  wire        i_clk,
    input  wire        i_reset,
    input  wire [15:0] i_data,
    input  wire        i_valid,
    input  wire        i_last,
    input  wire [8:0]  i_length,
    input  wire [31:0] i_frame_id,
    input  wire        i_power_format,
    output wire        o_ready,
    output wire        o_commit,

    input  wire        i_peek,
    input  wire [31:0] i_index,
    input  wire        i_release,
    input  wire        i_clear,
    output wire        o_command_error,
    output wire        o_peek_valid,
    output wire [15:0] o_data,
    output wire        o_valid,
    output wire [8:0]  o_length,
    output wire [31:0] o_frame_id,
    output wire        o_power_format,
    output wire [10:0] o_word_count,
    output wire [4:0]  o_frame_count,
    output wire        o_blocked
);
    reg [41:0] headers [0:15];
    reg [4:0] write_ptr;
    reg [4:0] read_ptr;
    reg writing_frame;
    wire [41:0] head = headers[read_ptr[3:0]];
    wire [10:0] free_words = 11'd1024 - o_word_count;
    wire enough_space = (i_length != 0) && (free_words >= {2'b0, i_length}) && (o_frame_count < 5'd16);
    wire clear_queue = i_clear && !writing_frame;
    wire pop_frame = i_release && o_valid && !i_clear && !i_reset;
    wire write_word = i_valid && o_ready;
    wire full;

    assign o_frame_count = write_ptr - read_ptr;
    assign o_valid = (o_frame_count != 0);
    assign o_length = o_valid ? head[8:0] : 9'd0;
    assign o_frame_id = o_valid ? head[40:9] : 32'd0;
    assign o_power_format = o_valid && head[41];
    assign o_peek_valid = o_valid && (i_index < {23'd0, o_length});
    assign o_command_error = (i_clear && writing_frame) || (i_release && !i_clear && !o_valid);
    assign o_ready = !i_reset && !clear_queue && !full && (writing_frame || enough_space);
    assign o_commit = write_word && i_last;
    assign o_blocked = i_valid && !o_ready && !clear_queue && !i_reset;

    speech_fifo samples (
        .i_clk(i_clk), .i_reset(i_reset || clear_queue), .i_write(write_word), .i_data(i_data),
        .i_peek(i_peek && o_peek_valid), .i_offset(i_index[9:0]), .i_release(pop_frame),
        .i_release_count({2'b0, o_length}), .o_data(o_data), .o_level(o_word_count), .o_full(full)
    );

    always @(posedge i_clk) begin
        if (o_commit)
            headers[write_ptr[3:0]] <= {i_power_format, i_frame_id, i_length};
        if (i_reset || clear_queue) begin
            writing_frame <= 1'b0;
            write_ptr     <= 0;
            read_ptr      <= 0;
        end else begin
            if (write_word)
                writing_frame <= !i_last;
            if (o_commit)
                write_ptr <= write_ptr + 1'b1;
            if (pop_frame)
                read_ptr <= read_ptr + 1'b1;
        end
    end
endmodule
