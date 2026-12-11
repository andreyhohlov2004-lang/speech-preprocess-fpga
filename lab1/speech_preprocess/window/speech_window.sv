module speech_window (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic signed [15:0] i_data,
  input  logic        [8:0]  i_index,
  input  logic               i_valid,
  input  logic               i_last,
  output logic               o_ready,

  input  logic               i_bypass,
  input  logic               i_saturate,
  input  logic        [8:0]  i_padding_count,
  output logic               o_coefficient_read,
  input  logic signed [15:0] i_coefficient,

  input  logic               i_ready,
  output logic  signed [15:0] o_data,
  output logic        [8:0]  o_index,
  output logic               o_valid,
  output logic               o_last
);
  localparam signed [31:0] MAX_PCM = 32'sd32767;
  localparam signed [31:0] MIN_PCM = -32'sd32768;

  logic tail_accepted;

  logic               sample_pending;
  logic signed [15:0] sample_data;
  logic        [8:0]  sample_index;
  logic               sample_bypass;
  logic               sample_saturate;
  logic               sample_last;
  logic        [8:0]  padding_left;
  logic        [8:0]  pad_index;

  logic output_slot;
  logic sample_accept;
  logic do_padding;
  logic finish_frame;
  logic signed [31:0] product;
  logic signed [31:0] scaled;

  assign output_slot = !o_valid || i_ready;
  assign sample_accept = i_valid && o_ready;
  assign do_padding = (i_padding_count != 0);
  assign finish_frame = o_valid && i_ready && o_last;
  assign product = sample_data * i_coefficient;
  assign scaled = product >>> 15;

  assign o_ready = !i_srst && !tail_accepted && (!sample_pending || output_slot);
  assign o_coefficient_read = sample_accept;

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      o_valid        <= 1'b0;
      o_last         <= 1'b0;
      o_data         <= 0;
      o_index        <= 0;
      sample_pending <= 1'b0;
      tail_accepted  <= 1'b0;
      padding_left   <= 0;
    end else begin
      if( finish_frame )
        tail_accepted <= 1'b0;

      if( sample_accept ) begin
        sample_pending  <= 1'b1;
        sample_data     <= i_data;
        sample_index    <= i_index;
        sample_bypass   <= i_bypass;
        sample_saturate <= i_saturate;
        sample_last     <= i_last && !do_padding;
        if( i_last ) begin
          tail_accepted <= 1'b1;
          if( do_padding ) begin
            padding_left <= i_padding_count;
            pad_index    <= i_index + 1'b1;
          end
        end
      end else if( output_slot ) begin
        sample_pending <= 1'b0;
      end

      if( output_slot ) begin
        o_valid <= sample_pending || (padding_left != 0);
        o_last  <= 1'b0;
        if( sample_pending ) begin
          o_index <= sample_index;
          o_last  <= sample_last;
          if( sample_bypass )
            o_data <= sample_data;
          else if( sample_saturate && scaled > MAX_PCM )
            o_data <= MAX_PCM[15:0];
          else if( sample_saturate && scaled < MIN_PCM )
            o_data <= MIN_PCM[15:0];
          else
            o_data <= scaled[15:0];
        end else if( padding_left != 0 ) begin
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
