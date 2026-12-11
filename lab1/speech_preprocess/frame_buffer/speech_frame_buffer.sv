module speech_frame_buffer (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic signed [15:0] i_data,
  input  logic               i_valid,
  input  logic               i_frame_enable,
  input  logic        [8:0]  i_frame_length,
  input  logic        [8:0]  i_frame_hop,
  input  logic               i_ready,
  output logic  signed [15:0] o_data,
  output logic        [8:0]  o_index,
  output logic               o_valid,
  output logic               o_last,
  output logic               o_frame_ready,
  output logic               o_frame_start,
  output logic               o_overflow,
  output logic        [9:0]  o_level,
  output logic        [8:0]  o_write_ptr
);
  localparam [9:0] CAPACITY = 10'd512;

  logic signed [15:0] samples [0:511];

  // The low nine bits address RAM. The extra bit distinguishes full from empty.
  logic [9:0] write_ptr;
  logic [9:0] frame_start;
  logic [9:0] read_ptr;
  logic [8:0] read_index;
  logic [8:0] active_last;
  logic [8:0] active_hop;
  logic reading;

  logic [9:0] next_frame_start;
  logic [9:0] oldest_needed;
  logic [9:0] used;
  logic [9:0] frame_available;
  logic output_slot;
  logic write_sample;
  logic read_sample;

  assign next_frame_start = frame_start + {1'b0, active_hop};
  assign oldest_needed = !reading ? frame_start :
    (read_index < active_hop ? read_ptr : next_frame_start);
  assign used = write_ptr - oldest_needed;
  assign frame_available = write_ptr - frame_start;
  assign output_slot = !o_valid || i_ready;
  assign write_sample = i_valid && (used < CAPACITY) && !i_srst;
  assign read_sample = reading && output_slot && !i_srst;

  assign o_frame_ready = !reading && (i_frame_length != 0) &&
    (frame_available >= {1'b0, i_frame_length}) && !i_srst;
  assign o_frame_start = o_frame_ready && i_frame_enable;
  assign o_overflow = i_valid && (used == CAPACITY) && !i_srst;
  assign o_level = used;
  assign o_write_ptr = write_ptr[8:0];

  always_ff @( posedge i_clk ) begin
    if( write_sample )
      samples[write_ptr[8:0]] <= i_data;
    if( read_sample )
      o_data <= samples[read_ptr[8:0]];
  end

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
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
      if( write_sample )
        write_ptr <= write_ptr + 1'b1;

      if( o_frame_start ) begin
        read_ptr   <= frame_start;
        read_index <= 0;
        active_last <= i_frame_length - 1'b1;
        active_hop  <= i_frame_hop;
        reading    <= 1'b1;
      end

      if( output_slot ) begin
        o_valid <= read_sample;
        o_last  <= read_sample && (read_index == active_last);
      end

      if( read_sample ) begin
        o_index <= read_index;
        if( read_index == active_last ) begin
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
