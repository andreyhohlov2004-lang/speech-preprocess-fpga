module speech_frame_buffer (
    input  wire               i_clk,
    input  wire               i_reset,
    input  wire signed [15:0] i_data,
    input  wire               i_valid,
    input  wire               i_frame_enable,
    input  wire        [8:0]  i_frame_length,
    input  wire        [8:0]  i_frame_hop,
    input  wire               i_ready,
    output reg  signed [15:0] o_data,
    output reg         [8:0]  o_index,
    output reg                o_valid,
    output reg                o_last,
    output wire               o_frame_ready,
    output wire               o_frame_start,
    output wire               o_overflow,
    output wire        [9:0]  o_level,
    output wire        [8:0]  o_write_ptr
);
    localparam [9:0] CAPACITY = 10'd512;

    reg signed [15:0] samples [0:511];

    // The low nine bits address RAM. The extra bit distinguishes full from empty.
    reg [9:0] write_ptr;
    reg [9:0] frame_start;
    reg [9:0] read_ptr;
    reg [8:0] read_index;
    reg [8:0] active_last;
    reg [8:0] active_hop;
    reg reading;

    wire [9:0] next_frame_start = frame_start + {1'b0, active_hop};
    wire [9:0] oldest_needed = !reading ? frame_start :
        (read_index < active_hop ? read_ptr : next_frame_start);
    wire [9:0] used = write_ptr - oldest_needed;
    wire [9:0] frame_available = write_ptr - frame_start;
    wire output_slot = !o_valid || i_ready;
    wire write_sample = i_valid && (used < CAPACITY) && !i_reset;
    wire read_sample = reading && output_slot && !i_reset;

    assign o_frame_ready = !reading && (i_frame_length != 0) &&
        (frame_available >= {1'b0, i_frame_length}) && !i_reset;
    assign o_frame_start = o_frame_ready && i_frame_enable;
    assign o_overflow = i_valid && (used == CAPACITY) && !i_reset;
    assign o_level = used;
    assign o_write_ptr = write_ptr[8:0];

    always @(posedge i_clk) begin
        if (write_sample)
            samples[write_ptr[8:0]] <= i_data;
        if (read_sample)
            o_data <= samples[read_ptr[8:0]];
    end

    always @(posedge i_clk) begin
        if (i_reset) begin
            write_ptr   <= 0;
            frame_start <= 0;
            read_ptr    <= 0;
            read_index  <= 0;
            active_last <= 0;
            active_hop  <= 0;
            reading     <= 1'b0;
            o_valid     <= 1'b0;
            o_last      <= 1'b0;
            o_index     <= 0;
        end else begin
            if (write_sample)
                write_ptr <= write_ptr + 1'b1;

            if (o_frame_start) begin
                read_ptr   <= frame_start;
                read_index <= 0;
                active_last <= i_frame_length - 1'b1;
                active_hop  <= i_frame_hop;
                reading    <= 1'b1;
            end

            if (output_slot) begin
                o_valid <= read_sample;
                o_last  <= read_sample && (read_index == active_last);
            end

            if (read_sample) begin
                o_index <= read_index;
                if (read_index == active_last) begin
                    frame_start <= next_frame_start;
                    reading     <= 1'b0;
                end else begin
                    read_ptr   <= read_ptr + 1'b1;
                    read_index <= read_index + 1'b1;
                end
            end
        end
    end
endmodule
