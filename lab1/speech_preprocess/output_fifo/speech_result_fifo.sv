module speech_result_fifo (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic        [15:0] i_data,
  input  logic               i_valid,
  input  logic               i_last,
  input  logic        [8:0]  i_length,
  input  logic        [31:0] i_frame_id,
  input  logic               i_power_format,
  output logic               o_ready,
  output logic               o_commit,

  input  logic               i_peek,
  input  logic        [31:0] i_index,
  input  logic               i_release,
  input  logic               i_clear,
  output logic               o_command_error,
  output logic               o_peek_valid,
  output logic        [15:0] o_data,
  output logic               o_valid,
  output logic        [8:0]  o_length,
  output logic        [31:0] o_frame_id,
  output logic               o_power_format,
  output logic        [10:0] o_word_count,
  output logic        [4:0]  o_frame_count,
  output logic               o_blocked
);
  logic [41:0] headers [0:15];
  logic [4:0] write_ptr;
  logic [4:0] read_ptr;
  logic writing_frame;
  logic [41:0] head;
  logic [10:0] free_words;
  logic enough_space;
  logic clear_queue;
  logic pop_frame;
  logic write_word;

  assign head = headers[read_ptr[3:0]];
  assign free_words = 11'd1024 - o_word_count;
  assign enough_space = (i_length != 0) && (free_words >= {2'b0, i_length}) && (o_frame_count < 5'd16);
  assign clear_queue = i_clear && !writing_frame;
  assign pop_frame = i_release && o_valid && !i_clear && !i_srst;
  assign write_word = i_valid && o_ready;
  logic full;

  assign o_frame_count = write_ptr - read_ptr;
  assign o_valid = (o_frame_count != 0);
  assign o_length = o_valid ? head[8:0] : 9'd0;
  assign o_frame_id = o_valid ? head[40:9] : 32'd0;
  assign o_power_format = o_valid && head[41];
  assign o_peek_valid = o_valid && (i_index < {23'd0, o_length});
  assign o_command_error = (i_clear && writing_frame) || (i_release && !i_clear && !o_valid);
  assign o_ready = !i_srst && !clear_queue && !full && (writing_frame || enough_space);
  assign o_commit = write_word && i_last;
  assign o_blocked = i_valid && !o_ready && !clear_queue && !i_srst;

  speech_fifo samples (
    .i_clk           ( i_clk ),
    .i_srst          ( i_srst || clear_queue ),
    .i_write         ( write_word ),
    .i_data          ( i_data ),
    .i_peek          ( i_peek && o_peek_valid ),
    .i_offset        ( i_index[9:0] ),
    .i_release       ( pop_frame ),
    .i_release_count ( {2'b0, o_length} ),
    .o_data          ( o_data ),
    .o_level         ( o_word_count ),
    .o_full          ( full )
  );

  always_ff @( posedge i_clk ) begin
    if( o_commit )
      headers[write_ptr[3:0]] <= {i_power_format, i_frame_id, i_length};
    if( i_srst || clear_queue ) begin
      writing_frame <= 1'b0;
      write_ptr     <= 0;
      read_ptr      <= 0;
    end else begin
      if( write_word )
        writing_frame <= !i_last;
      if( o_commit )
        write_ptr <= write_ptr + 1'b1;
      if( pop_frame )
        read_ptr <= read_ptr + 1'b1;
    end
  end
endmodule
