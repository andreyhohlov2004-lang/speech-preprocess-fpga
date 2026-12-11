module speech_preprocess (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_input_write,
  input  logic        [9:0]  i_input_write_addr,
  input  logic signed [15:0] i_input_write_data,
  output logic               o_input_write_ready,
  input  logic               i_input_start,
  input  logic        [9:0]  i_input_base,
  input  logic        [10:0] i_input_length,
  output logic               o_input_busy,
  output logic               o_input_done,
  output logic               o_input_error,

  input  logic               i_enable,
  input  logic               i_start,
  input  logic               i_continuous,
  input  logic        [8:0]  i_frame_length,
  input  logic        [8:0]  i_frame_hop,
  input  logic               i_bypass_fir,
  input  logic signed [15:0] i_fir_alpha,
  input  logic               i_bypass_window,
  input  logic        [1:0]  i_window_type,
  input  logic               i_window_from_ram,
  input  logic               i_window_saturate,
  input  logic        [9:0]  i_fft_length,
  input  logic               i_zero_padding,
  input  logic               i_fft_inverse,
  input  logic               i_fft_unscaled,
  input  logic               i_fft_saturate,
  input  logic               i_bypass_mel,
  input  logic        [6:0]  i_mel_bands,
  input  logic               i_log_enable,
  input  logic               i_mean_sub,
  input  logic               i_var_norm,
  input  logic               i_feature_clip,
  input  logic               i_feature_saturate,
  input  logic        [3:0]  i_feature_shift,

  input  logic               i_window_coeff_write,
  input  logic               i_window_coeff_read,
  input  logic        [8:0]  i_window_coeff_addr,
  input  logic signed [15:0] i_window_coeff_data,
  output logic signed [15:0] o_window_coeff_data,
  output logic               o_window_coeff_valid,
  output logic               o_window_coeff_error,
  input  logic               i_mel_coeff_write,
  input  logic               i_mel_coeff_read,
  input  logic        [9:0]  i_mel_coeff_addr,
  input  logic        [21:0] i_mel_coeff_data,
  output logic        [21:0] o_mel_coeff_data,
  output logic               o_mel_coeff_valid,
  output logic               o_mel_coeff_error,

  input  logic               i_result_read,
  input  logic        [8:0]  i_result_index,
  input  logic               i_result_release,
  input  logic               i_result_clear,
  output logic        [15:0] o_result_data,
  output logic               o_result_read_valid,
  output logic               o_result_available,
  output logic        [8:0]  o_result_length,
  output logic        [31:0] o_result_frame_id,
  output logic               o_result_is_power,
  output logic        [10:0] o_result_words,
  output logic        [4:0]  o_result_frames,
  output logic               o_result_blocked,
  output logic               o_result_error,

  output logic               o_busy,
  output logic               o_frame_start,
  output logic               o_frame_done,
  output logic               o_fft_done,
  output logic               o_fft_error,
  output logic               o_config_error,
  output logic        [9:0]  o_buffer_level
`ifdef SPEECH_REGISTER_BRIDGE
  , output logic             o_sample_accepted
  , output logic      [10:0] o_input_remaining
  , output logic      [8:0]  o_buffer_write_ptr
  , output logic             o_buffer_overflow
  , output logic             o_window_busy
  , output logic             o_fft_busy
  , output logic             o_power_busy
  , output logic             o_mel_busy
  , input  logic      [3:0]  i_debug_block
  , input  logic             i_debug_high
  , input  logic             i_debug_signed
  , output logic       [31:0] o_debug_data
`endif
);
  logic start_pending, frame_active, window_active;
  logic active_window_ram, active_hann, active_bypass_window, active_window_saturate;
  logic active_bypass_mel, active_log, active_mean, active_var, active_clip, active_saturate;
  logic [3:0] active_fft_log, active_shift;
  logic [6:0] active_bands;
  logic [8:0] active_padding, active_result_length;
  logic [31:0] next_frame_id, active_frame_id;

  logic signed [15:0] input_sample, fir_sample, frame_sample, window_sample, window_coeff;
  logic input_valid, input_ready, fir_ready, fir_valid, buffer_overflow;
  logic frame_valid, frame_last, window_input_ready, window_valid, window_last, window_ready, window_coeff_read;
  logic [8:0] frame_index, window_index;
  logic fft_idle, fft_valid, fft_last, fft_output_ready;
  logic signed [25:0] fft_real, fft_imag;
  logic [8:0] fft_index, power_index;
  logic [52:0] power;
  logic power_valid, power_last, power_ready, mel_ready, mel_valid, mel_last, norm_ready;
  logic coeff_read, norm_valid, norm_last, fifo_ready, fifo_peek_valid, fifo_error;
  logic [9:0] coeff_addr;
  logic [21:0] mel_coeff;
  logic [63:0] energy;
  logic [22:0] log_value;
  logic signed [15:0] normalized;

`ifdef SPEECH_REGISTER_BRIDGE
  logic spectrum_started;
  always_ff @( posedge i_clk ) begin
    if( i_srst || o_frame_done || o_fft_error || o_frame_start )
      spectrum_started <= 1'b0;
    else if( o_fft_done )
      spectrum_started <= 1'b1;
  end

  assign o_sample_accepted = input_valid && input_ready;
  assign o_buffer_overflow = buffer_overflow;
  assign o_window_busy = window_active;
  assign o_fft_busy = !fft_idle && !window_active;
  assign o_power_busy = fft_valid || power_valid;
  assign o_mel_busy = spectrum_started && !active_bypass_mel;

  always_comb begin
    case( i_debug_block )
      4'd0: o_debug_data = {{16{i_debug_signed && input_sample[15]}}, input_sample};
      4'd1: o_debug_data = {{16{i_debug_signed && fir_sample[15]}}, fir_sample};
      4'd2: o_debug_data = {{16{i_debug_signed && frame_sample[15]}}, frame_sample};
      4'd3: o_debug_data = {{16{i_debug_signed && window_sample[15]}}, window_sample};
      4'd4: o_debug_data = i_debug_high ? {{6{i_debug_signed && fft_imag[25]}}, fft_imag} :
                         {{6{i_debug_signed && fft_real[25]}}, fft_real};
      4'd5: o_debug_data = i_debug_high ? {11'd0, power[52:32]} : power[31:0];
      4'd6: o_debug_data = i_debug_high ? energy[63:32] : energy[31:0];
      4'd7: o_debug_data = {{16{i_debug_signed && normalized[15]}}, normalized};
      default: o_debug_data = 32'd0;
    endcase
  end
`endif

  logic [11:0] input_end;
  logic input_start_ok;
  logic [3:0] fft_log;
  logic [9:0] padding;
  logic config_error;
  logic frame_enable;
  logic use_window_ram;
  logic mel_start;
  logic mel_host_error;
  logic mel_host_read;
  logic result_peek;
  logic [15:0] power_word;

  assign input_end = {2'b0, i_input_base} + {1'b0, i_input_length};
  assign input_start_ok = !o_input_busy && (i_input_length != 0) && (input_end <= 12'd1024);
  assign fft_log = fft_log2(i_fft_length);
  assign padding = i_fft_length - {1'b0, i_frame_length};
  assign config_error = (i_frame_length == 0) || (i_frame_length > 9'd400) ||
    (i_frame_hop == 0) || (i_frame_hop > i_frame_length) || (fft_log == 0) ||
    (i_fft_length < {1'b0, i_frame_length}) || (!i_zero_padding && (padding != 0)) ||
    (!i_bypass_mel && ((i_mel_bands == 0) || (i_mel_bands > 7'd64)));
  assign frame_enable = i_enable && !frame_active && fft_idle && !config_error &&
    (i_continuous || i_start || start_pending);
  assign use_window_ram = i_window_from_ram || (i_window_type == 2'b11);
  assign mel_start = o_frame_start && !i_bypass_mel;
  assign mel_host_error = (i_mel_coeff_addr >= 10'd514) || frame_active || o_frame_start ||
    (i_mel_coeff_write && (i_mel_coeff_read || (i_mel_coeff_data[15:0] > 16'd32768)));
  assign mel_host_read = i_mel_coeff_read && !mel_host_error && !i_srst;
  assign result_peek = i_result_read && !i_result_clear && !i_srst;
  assign power_word = (power > 53'd65535) ? 16'hffff : power[15:0];

  assign o_input_write_ready = !i_srst && !o_input_busy;
  assign o_input_error = !i_srst && (buffer_overflow ||
    (i_input_start && !input_start_ok) || (i_input_write && !o_input_write_ready));
  // One FIR output can be in flight while the RAM supplies another sample.
  assign input_ready = !i_srst && fir_ready && (o_buffer_level < 10'd511);
  assign o_busy = o_input_busy || frame_active;
  assign o_config_error = !i_srst && config_error;
  assign o_mel_coeff_error = !i_srst && (i_mel_coeff_write || i_mel_coeff_read) && mel_host_error;
  assign o_result_error = !i_srst && (fifo_error || (i_result_read && (!fifo_peek_valid || i_result_clear)));
  assign power_ready = active_bypass_mel ? fifo_ready : mel_ready;

  function [3:0] fft_log2;
    input logic [9:0] length;
    begin
      case( length )
        10'd2: fft_log2 = 1;
        10'd4: fft_log2 = 2;
        10'd8: fft_log2 = 3;
        10'd16: fft_log2 = 4;
        10'd32: fft_log2 = 5;
        10'd64: fft_log2 = 6;
        10'd128: fft_log2 = 7;
        10'd256: fft_log2 = 8;
        10'd512: fft_log2 = 9;
        default: fft_log2 = 0;
      endcase
    end
  endfunction

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      start_pending       <= 1'b0;
      frame_active        <= 1'b0;
      window_active       <= 1'b0;
      next_frame_id       <= 0;
      o_mel_coeff_valid   <= 1'b0;
      o_result_read_valid <= 1'b0;
    end else begin
      o_mel_coeff_valid   <= mel_host_read;
      o_result_read_valid <= result_peek && fifo_peek_valid;
      if( !i_enable || i_continuous || o_frame_start )
        start_pending <= 1'b0;
      else if( i_start )
        start_pending <= 1'b1;

      if( o_frame_start ) begin
        frame_active         <= 1'b1;
        window_active        <= 1'b1;
        active_frame_id      <= next_frame_id;
        next_frame_id        <= next_frame_id + 1'b1;
        active_window_ram    <= use_window_ram;
        active_hann          <= (i_window_type == 2'b10);
        active_bypass_window <= i_bypass_window ||
          (!use_window_ram && ((i_window_type == 2'b00) || (i_frame_length == 9'd1)));
        active_window_saturate <= i_window_saturate;
        active_padding       <= i_zero_padding ? padding[8:0] : 9'd0;
        active_bypass_mel    <= i_bypass_mel;
        active_log           <= i_log_enable;
        active_mean          <= i_mean_sub;
        active_var           <= i_var_norm;
        active_clip          <= i_feature_clip;
        active_saturate      <= i_feature_saturate;
        active_fft_log       <= fft_log;
        active_shift         <= i_feature_shift;
        active_bands         <= i_mel_bands;
        active_result_length <= i_bypass_mel ? (i_fft_length[9:1] + 1'b1) : {2'b0, i_mel_bands};
      end else begin
        if( window_valid && window_ready && window_last )
          window_active <= 1'b0;
        if( o_frame_done || o_fft_error )
          frame_active <= 1'b0;
      end
    end
  end

  speech_input_ram input_memory (
    .i_clk(i_clk),
    .i_srst(i_srst),
    .i_write(i_input_write && o_input_write_ready),
    .i_write_addr(i_input_write_addr),
    .i_write_data(i_input_write_data),
    .i_start(i_input_start && input_start_ok && !i_srst),
    .i_base(i_input_base),
    .i_length(i_input_length),
    .i_ready(input_ready),
    .o_data(input_sample),
    .o_valid(input_valid),
    .o_busy(o_input_busy),
    .o_done(o_input_done),
    .o_remaining(
`ifdef SPEECH_REGISTER_BRIDGE
      o_input_remaining
`endif
    )
  );

  fir_preemphasis fir (
    .i_clk              ( i_clk ),
    .i_srst             ( i_srst ),
    .i_data             ( input_sample ),
    .i_valid            ( input_valid && input_ready ),
    .i_fir_enable       ( i_enable ),
    .i_fir_bypass       ( i_bypass_fir ),
    .i_fir_soft_reset   ( 1'b0 ),
    .i_fir_alpha        ( i_fir_alpha ),
    .o_data             ( fir_sample ),
    .o_valid            ( fir_valid ),
    .o_fir_ready        ( fir_ready ),
    .o_fir_busy         (),
    .o_fir_result_valid ()
  );

  speech_frame_buffer frame_buffer (
    .i_clk(i_clk),
    .i_srst(i_srst),
    .i_data(fir_sample),
    .i_valid(fir_valid),
    .i_frame_enable(frame_enable),
    .i_frame_length(i_frame_length),
    .i_frame_hop(i_frame_hop),
    .i_ready(window_input_ready),
    .o_data(frame_sample),
    .o_index(frame_index),
    .o_valid(frame_valid),
    .o_last(frame_last),
    .o_frame_ready(),
    .o_frame_start(o_frame_start),
    .o_overflow(buffer_overflow),
    .o_level(o_buffer_level),
    .o_write_ptr(
`ifdef SPEECH_REGISTER_BRIDGE
      o_buffer_write_ptr
`endif
    )
  );

  window_coefficients window_table (
    .i_clk             ( i_clk ),
    .i_srst            ( i_srst ),
    .i_frame_start     ( o_frame_start ),
    .i_frame_length    ( i_frame_length ),
    .i_sample_read     ( window_coeff_read ),
    .i_sample_index    ( frame_index ),
    .i_sample_use_ram  ( active_window_ram ),
    .i_sample_use_hann ( active_hann ),
    .o_coefficient     ( window_coeff ),
    .i_write_blocked   ( window_active || o_frame_start ),
    .i_host_addr       ( i_window_coeff_addr ),
    .i_host_data       ( i_window_coeff_data ),
    .i_host_write      ( i_window_coeff_write ),
    .i_host_read       ( i_window_coeff_read ),
    .o_host_error      ( o_window_coeff_error ),
    .o_host_valid      ( o_window_coeff_valid ),
    .o_host_data       ( o_window_coeff_data )
  );

  speech_window window_stage (
    .i_clk              ( i_clk ),
    .i_srst             ( i_srst ),
    .i_data             ( frame_sample ),
    .i_index            ( frame_index ),
    .i_valid            ( frame_valid ),
    .i_last             ( frame_last ),
    .o_ready            ( window_input_ready ),
    .i_bypass           ( active_bypass_window ),
    .i_saturate         ( active_window_saturate ),
    .i_padding_count    ( active_padding ),
    .o_coefficient_read ( window_coeff_read ),
    .i_coefficient      ( window_coeff ),
    .i_ready            ( window_ready ),
    .o_data             ( window_sample ),
    .o_index            ( window_index ),
    .o_valid            ( window_valid ),
    .o_last             ( window_last )
  );

  speech_fft fft (
    .i_clk        ( i_clk ),
    .i_srst       ( i_srst ),
    .i_start      ( o_frame_start ),
    .i_log_length ( fft_log ),
    .i_inverse    ( i_fft_inverse ),
    .i_unscaled   ( i_fft_unscaled ),
    .i_saturate   ( i_fft_saturate ),
    .i_data       ( window_sample ),
    .i_index      ( window_index ),
    .i_valid      ( window_valid ),
    .i_last       ( window_last ),
    .o_ready      ( window_ready ),
    .o_idle       ( fft_idle ),
    .o_done       ( o_fft_done ),
    .o_error      ( o_fft_error ),
    .i_ready      ( fft_output_ready ),
    .o_real       ( fft_real ),
    .o_imag       ( fft_imag ),
    .o_index      ( fft_index ),
    .o_valid      ( fft_valid ),
    .o_last       ( fft_last )
  );

  speech_power spectrum_power (
    .i_clk   ( i_clk ),
    .i_srst  ( i_srst || o_fft_error ),
    .i_real  ( fft_real ),
    .i_imag  ( fft_imag ),
    .i_index ( fft_index ),
    .i_valid ( fft_valid ),
    .i_last  ( fft_last ),
    .o_ready ( fft_output_ready ),
    .i_ready ( power_ready ),
    .o_data  ( power ),
    .o_index ( power_index ),
    .o_valid ( power_valid ),
    .o_last  ( power_last )
  );

  speech_mel_coefficients mel_table (
    .i_clk          ( i_clk ),
    .i_read         ( coeff_read ),
    .i_address      ( coeff_addr ),
    .o_coefficient  ( mel_coeff ),
    .i_host_write   ( i_mel_coeff_write && !mel_host_error && !i_srst ),
    .i_host_read    ( mel_host_read ),
    .i_host_address ( i_mel_coeff_addr ),
    .i_host_data    ( i_mel_coeff_data ),
    .o_host_data    ( o_mel_coeff_data )
  );

  speech_mel mel (
    .i_clk            ( i_clk ),
    .i_srst           ( i_srst || o_fft_error ),
    .i_start          ( mel_start ),
    .i_band_count     ( active_bands ),
    .i_log_fft_length ( active_fft_log ),
    .i_power          ( power ),
    .i_index          ( power_index ),
    .i_valid          ( power_valid && !active_bypass_mel ),
    .i_last           ( power_last ),
    .o_ready          ( mel_ready ),
    .o_coeff_read     ( coeff_read ),
    .o_coeff_addr     ( coeff_addr ),
    .i_coefficient    ( mel_coeff ),
    .i_ready          ( norm_ready ),
    .o_data           ( energy ),
    .o_valid          ( mel_valid ),
    .o_last           ( mel_last )
  );

  speech_log2 logarithm (
    .i_enable ( active_log ),
    .i_energy ( energy ),
    .o_data   ( log_value )
  );

  speech_normalization normalize (
    .i_clk        ( i_clk ),
    .i_srst       ( i_srst || o_fft_error ),
    .i_start      ( mel_start ),
    .i_band_count ( active_bands ),
    .i_mean_sub   ( active_mean ),
    .i_var_norm   ( active_var ),
    .i_clip       ( active_clip ),
    .i_saturate   ( active_saturate ),
    .i_shift      ( active_shift ),
    .i_data       ( log_value ),
    .i_valid      ( mel_valid ),
    .i_last       ( mel_last ),
    .o_ready      ( norm_ready ),
    .i_ready      ( fifo_ready && !active_bypass_mel ),
    .o_data       ( normalized ),
    .o_valid      ( norm_valid ),
    .o_last       ( norm_last )
  );

  speech_result_fifo output_fifo (
    .i_clk           ( i_clk ),
    .i_srst          ( i_srst ),
    .i_data          ( active_bypass_mel ? power_word : normalized ),
    .i_valid         ( active_bypass_mel ? power_valid : norm_valid ),
    .i_last          ( active_bypass_mel ? power_last : norm_last ),
    .i_length        ( active_result_length ),
    .i_frame_id      ( active_frame_id ),
    .i_power_format  ( active_bypass_mel ),
    .o_ready         ( fifo_ready ),
    .o_commit        ( o_frame_done ),
    .i_peek          ( result_peek ),
    .i_index         ( {23'd0, i_result_index} ),
    .i_release       ( i_result_release ),
    .i_clear         ( i_result_clear ),
    .o_command_error ( fifo_error ),
    .o_peek_valid    ( fifo_peek_valid ),
    .o_data          ( o_result_data ),
    .o_valid         ( o_result_available ),
    .o_length        ( o_result_length ),
    .o_frame_id      ( o_result_frame_id ),
    .o_power_format  ( o_result_is_power ),
    .o_word_count    ( o_result_words ),
    .o_frame_count   ( o_result_frames ),
    .o_blocked       ( o_result_blocked )
  );
endmodule
