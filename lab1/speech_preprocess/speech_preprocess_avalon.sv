module speech_preprocess_avalon (
  input  logic               i_clk,
  input  logic               i_srst_n,

  input  logic        [5:0]  i_avs_address,
  input  logic               i_avs_read,
  input  logic               i_avs_write,
  input  logic        [31:0] i_avs_writedata,
  input  logic        [3:0]  i_avs_byteenable,

  output logic               o_avs_waitrequest,
  output logic        [31:0] o_avs_readdata,
  output logic               o_avs_readdatavalid,

  output logic               o_irq
);
  speech_registers_pkg::speech_registers__in_t hw_in;
  speech_registers_pkg::speech_registers__out_t hw_out;

  logic srst;
  logic register_wait;
  logic soft_reset;
  logic reset_core;
  logic bus_enabled;
  logic [31:0] frame_length;
  logic [31:0] frame_hop;
  logic [31:0] fft_length;
  logic [31:0] input_addr;
  logic [31:0] input_base;
  logic [31:0] input_length;
  logic [31:0] result_addr;
  logic [31:0] window_addr;
  logic [31:0] mel_addr;
  logic [31:0] mel_data;
  logic fft_enable;
  logic fft_start;

  assign soft_reset = hw_out.CONTROL.soft_reset.value;
  assign srst = !i_srst_n;
  assign reset_core = srst || soft_reset;
  assign bus_enabled = !srst && !soft_reset;
  assign frame_length = hw_out.FRAME_LENGTH.value.value;
  assign frame_hop = hw_out.FRAME_HOP.value.value;
  assign fft_length = hw_out.FFT_LENGTH.value.value;
  assign input_addr = hw_out.INPUT_ADDR.value.value;
  assign input_base = hw_out.INPUT_BASE.value.value;
  assign input_length = hw_out.INPUT_LENGTH.value.value;
  assign result_addr = hw_out.RESULT_ADDR.value.value;
  assign window_addr = hw_out.WINDOW_ADDR.value.value;
  assign mel_addr = hw_out.MEL_COEF_ADDR.value.value;
  assign mel_data = hw_out.MEL_COEF_DATA.value.value;
  assign fft_enable = hw_out.FFT_CFG.fft_enable.value;
  assign fft_start = hw_out.FFT_CFG.fft_start.value;

  logic input_ready, input_busy, input_done, input_error, sample_accepted;
  logic [10:0] input_remaining;
  logic buffer_overflow, window_busy, fft_busy, power_busy, mel_busy;
  logic [9:0] buffer_level;
  logic [8:0] buffer_write_ptr;
  logic window_coeff_valid, window_coeff_error, mel_coeff_valid, mel_coeff_error;
  logic signed [15:0] window_coeff;
  logic [21:0] mel_coeff;
  logic result_read_valid, result_available, result_is_power, result_blocked, result_error;
  logic [15:0] result_data;
  logic [8:0] result_length;
  logic [31:0] result_frame_id;
  logic [10:0] result_words;
  logic [4:0] result_frames;
  logic core_busy, frame_start, frame_done, fft_done, fft_error, core_config_error;
  logic [31:0] debug_data;

  logic input_req;
  logic input_write;
  logic input_start_req;
  logic [11:0] input_end;
  logic input_start;
  logic fifo_req;
  logic fifo_read;
  logic release_frame;
  logic clear_fifo;

  assign input_req = hw_out.INPUT_DATA.req && hw_out.INPUT_DATA.req_is_wr;
  assign input_write = input_req && !reset_core && input_ready && (input_addr < 32'd1024) &&
    (&hw_out.INPUT_DATA.wr_biten.pcm16);
  assign input_start_req = hw_out.INPUT_CMD.start.value;
  assign input_end = {2'b0, input_base[9:0]} + {1'b0, input_length[10:0]};
  assign input_start = input_start_req && !reset_core && !input_busy && (input_base < 32'd1024) &&
    (input_length != 0) && (input_length <= 32'd1024) && (input_end <= 12'd1024);
  assign fifo_req = hw_out.RESULT_DATA.req && !hw_out.RESULT_DATA.req_is_wr;
  assign fifo_read = fifo_req && !reset_core && result_available && (result_addr < {23'd0, result_length});
  assign release_frame = hw_out.RESULT_RELEASE.release_frame.value;
  assign clear_fifo = hw_out.RESULT_RELEASE.clear_all.value;

  logic window_write_req;
  logic window_read_req;
  logic mel_write_req;
  logic mel_read_req;
  logic window_command;
  logic mel_command;
  logic window_addr_bad;
  logic mel_addr_bad;
  logic mel_data_bad;
  logic window_error;
  logic mel_error;

  assign window_write_req = hw_out.WINDOW_CMD.write.value;
  assign window_read_req = hw_out.WINDOW_CMD.read.value;
  assign mel_write_req = hw_out.MEL_COEF_CMD.write.value;
  assign mel_read_req = hw_out.MEL_COEF_CMD.read.value;
  assign window_command = (window_write_req || window_read_req) && !reset_core;
  assign mel_command = (mel_write_req || mel_read_req) && !reset_core;
  assign window_addr_bad = window_addr >= 32'd400;
  assign mel_addr_bad = mel_addr >= 32'd514;
  assign mel_data_bad = mel_write_req && (mel_data[31:22] != 0);
  assign window_error = window_command && (window_addr_bad || window_coeff_error);
  assign mel_error = mel_command && (mel_addr_bad || mel_data_bad || mel_coeff_error);

  logic config_error;
  logic [8:0] error_events;
  logic [8:0] error_bits;

  assign config_error = core_config_error || (frame_length > 32'd400) || (frame_hop > frame_length) ||
    (fft_length > 32'd512) || (hw_out.SAMPLE_RATE.value.value != 32'd16000) ||
    (hw_out.SAMPLE_FORMAT.sample_width.value != 5'd16) || !hw_out.SAMPLE_FORMAT.signed_data.value ||
    (hw_out.SAMPLE_FORMAT.channel_mode.value != 2'd0) || (hw_out.FFT_CFG.scale_mode.value > 4'd1) ||
    (!(hw_out.CONTROL.bypass_mel.value || !hw_out.MEL_CFG.mel_enable.value) &&
     (hw_out.MEL_CFG.mel_bank_num.value > 8'd64));
  assign error_events = {
    (window_command && window_addr_bad) || (mel_command && mel_addr_bad),
    (config_error && hw_out.CONTROL.enable.value) || (input_start_req && !input_start) || (result_error && clear_fifo),
    result_blocked, mel_error, fft_error, window_error,
    (fifo_req && !fifo_read) || (result_error && release_frame), buffer_overflow,
    (input_req && !input_write) || (input_error && !buffer_overflow)
  };
  assign error_bits = {
    hw_out.ERROR_STATUS.coef_addr_error.value, hw_out.ERROR_STATUS.config_error.value,
    hw_out.ERROR_STATUS.result_overflow.value, hw_out.ERROR_STATUS.mel_error.value,
    hw_out.ERROR_STATUS.fft_error.value, hw_out.ERROR_STATUS.window_error.value,
    hw_out.ERROR_STATUS.buffer_underflow.value, hw_out.ERROR_STATUS.buffer_overflow.value,
    hw_out.ERROR_STATUS.input_overflow.value
  };
  logic input_ack, fifo_empty_ack, fft_armed, fft_done_latched;
  logic window_read_latched, mel_read_latched, window_cmd_busy, mel_cmd_busy;
  logic [31:0] samples_seen, frames_seen, results_seen;

  assign o_avs_waitrequest = !bus_enabled || register_wait;
  assign o_irq = (hw_out.IRQ_STATUS.frame_ready_irq.value && hw_out.IRQ_ENABLE.frame_ready_ie.value) ||
         (hw_out.IRQ_STATUS.fft_done_irq.value && hw_out.IRQ_ENABLE.fft_done_ie.value) ||
         (hw_out.IRQ_STATUS.result_ready_irq.value && hw_out.IRQ_ENABLE.result_ready_ie.value) ||
         (hw_out.IRQ_STATUS.error_irq.value && hw_out.IRQ_ENABLE.error_ie.value);

  always_ff @( posedge i_clk ) begin
    if( reset_core ) begin
      input_ack           <= 1'b0;
      fifo_empty_ack      <= 1'b0;
      fft_armed           <= 1'b0;
      fft_done_latched    <= 1'b0;
      window_read_latched <= 1'b0;
      mel_read_latched    <= 1'b0;
      window_cmd_busy     <= 1'b0;
      mel_cmd_busy        <= 1'b0;
    end else begin
      input_ack      <= input_req;
      fifo_empty_ack <= fifo_req && !fifo_read;
      window_cmd_busy <= window_command && !window_error;
      mel_cmd_busy    <= mel_command && !mel_error;
      if( frame_start || fft_enable )
        fft_armed <= 1'b0;
      else if( fft_start )
        fft_armed <= 1'b1;
      if( frame_start )
        fft_done_latched <= 1'b0;
      else if( fft_done )
        fft_done_latched <= 1'b1;
      if( window_command )
        window_read_latched <= 1'b0;
      else if( window_coeff_valid )
        window_read_latched <= 1'b1;
      if( mel_command )
        mel_read_latched <= 1'b0;
      else if( mel_coeff_valid )
        mel_read_latched <= 1'b1;
    end

    if( reset_core || hw_out.CONTROL.clear_counters.value ) begin
      samples_seen <= 0;
      frames_seen  <= 0;
      results_seen <= 0;
    end else begin
      if( sample_accepted ) samples_seen <= samples_seen + 1'b1;
      if( frame_start )     frames_seen  <= frames_seen + 1'b1;
      if( frame_done )      results_seen <= results_seen + 1'b1;
    end
  end

  always_comb begin
    hw_in = '0;
    hw_in.STATUS.ready.next        = input_ready;
    hw_in.STATUS.busy.next         = core_busy;
    hw_in.STATUS.buffer_ready.next = !config_error && ({22'd0, buffer_level} >= frame_length);
    hw_in.STATUS.window_busy.next  = window_busy;
    hw_in.STATUS.fft_busy.next     = fft_busy;
    hw_in.STATUS.power_busy.next   = power_busy;
    hw_in.STATUS.mel_busy.next     = mel_busy;
    hw_in.STATUS.result_valid.next = result_available;
    hw_in.STATUS.irq_pending.next  = o_irq;
    hw_in.STATUS.error.next        = |error_bits;

    hw_in.IRQ_STATUS.frame_ready_irq.hwset  = !reset_core && frame_start;
    hw_in.IRQ_STATUS.fft_done_irq.hwset     = !reset_core && fft_done;
    hw_in.IRQ_STATUS.result_ready_irq.hwset = !reset_core && frame_done;
    hw_in.IRQ_STATUS.error_irq.hwset        = !reset_core && (|(error_events & ~error_bits));
    hw_in.IRQ_STATUS.frame_ready_irq.hwclr  = soft_reset;
    hw_in.IRQ_STATUS.fft_done_irq.hwclr     = soft_reset;
    hw_in.IRQ_STATUS.result_ready_irq.hwclr = soft_reset;
    hw_in.IRQ_STATUS.error_irq.hwclr        = soft_reset;

    hw_in.SAMPLE_COUNT.value.next      = samples_seen;
    hw_in.BUFFER_LEVEL.value.next      = {22'd0, buffer_level};
    hw_in.BUFFER_WRITE_PTR.value.next  = {23'd0, buffer_write_ptr};
    hw_in.FRAME_COUNT.value.next       = frames_seen;
    hw_in.OUTPUT_COUNT.value.next      = results_seen;
    hw_in.FSM_STATE.value.next = result_blocked ? 32'd5 : window_busy ? 32'd2 :
      (fft_busy || power_busy) ? 32'd3 : mel_busy ? 32'd4 : input_busy ? 32'd1 : 32'd0;

    hw_in.ERROR_STATUS.input_overflow.hwset   = !reset_core && error_events[0];
    hw_in.ERROR_STATUS.buffer_overflow.hwset  = !reset_core && error_events[1];
    hw_in.ERROR_STATUS.buffer_underflow.hwset = !reset_core && error_events[2];
    hw_in.ERROR_STATUS.window_error.hwset     = !reset_core && error_events[3];
    hw_in.ERROR_STATUS.fft_error.hwset        = !reset_core && error_events[4];
    hw_in.ERROR_STATUS.mel_error.hwset        = !reset_core && error_events[5];
    hw_in.ERROR_STATUS.result_overflow.hwset  = !reset_core && error_events[6];
    hw_in.ERROR_STATUS.config_error.hwset     = !reset_core && error_events[7];
    hw_in.ERROR_STATUS.coef_addr_error.hwset  = !reset_core && error_events[8];
    hw_in.ERROR_STATUS.input_overflow.hwclr   = soft_reset;
    hw_in.ERROR_STATUS.buffer_overflow.hwclr  = soft_reset;
    hw_in.ERROR_STATUS.buffer_underflow.hwclr = soft_reset;
    hw_in.ERROR_STATUS.window_error.hwclr     = soft_reset;
    hw_in.ERROR_STATUS.fft_error.hwclr        = soft_reset;
    hw_in.ERROR_STATUS.mel_error.hwclr        = soft_reset;
    hw_in.ERROR_STATUS.result_overflow.hwclr  = soft_reset;
    hw_in.ERROR_STATUS.config_error.hwclr     = soft_reset;
    hw_in.ERROR_STATUS.coef_addr_error.hwclr  = soft_reset;

    hw_in.WINDOW_ADDR.value.next = (window_addr == 32'd399) ? 32'd0 : (window_addr + 1'b1);
    hw_in.WINDOW_ADDR.value.we = window_command && !window_error && hw_out.WINDOW_CMD.auto_increment.value;
    hw_in.WINDOW_DATA.value.next = {{16{window_coeff[15]}}, window_coeff};
    hw_in.WINDOW_DATA.value.we = window_coeff_valid && !reset_core;
    hw_in.WINDOW_CMD.busy.next = window_cmd_busy;
    hw_in.WINDOW_CMD.data_valid.next = window_read_latched;
    hw_in.WINDOW_CMD.error.hwset = window_error;
    hw_in.WINDOW_CMD.error.hwclr = soft_reset;

    hw_in.FFT_STATUS.ready.next = !(fft_busy || window_busy);
    hw_in.FFT_STATUS.busy.next = fft_busy;
    hw_in.FFT_STATUS.done.next = fft_done_latched;
    hw_in.FFT_STATUS.error.next = error_bits[4];

    hw_in.MEL_COEF_ADDR.value.next = (mel_addr == 32'd513) ? 32'd0 : (mel_addr + 1'b1);
    hw_in.MEL_COEF_ADDR.value.we = mel_command && !mel_error && hw_out.MEL_COEF_CMD.auto_increment.value;
    hw_in.MEL_COEF_DATA.value.next = {10'd0, mel_coeff};
    hw_in.MEL_COEF_DATA.value.we = mel_coeff_valid && !reset_core;
    hw_in.MEL_COEF_CMD.busy.next = mel_cmd_busy;
    hw_in.MEL_COEF_CMD.data_valid.next = mel_read_latched;
    hw_in.MEL_COEF_CMD.error.hwset = mel_error;
    hw_in.MEL_COEF_CMD.error.hwclr = soft_reset;

    hw_in.RESULT_DATA.rd_ack = result_read_valid || fifo_empty_ack;
    hw_in.RESULT_DATA.rd_data.value = result_read_valid ?
      {{16{!result_is_power && result_data[15]}}, result_data} : 32'd0;
    hw_in.RESULT_LENGTH.value.next = {23'd0, result_length};
    hw_in.RESULT_FRAME_ID.value.next = result_frame_id;
    hw_in.DEBUG_DATA.value.next = debug_data;

    hw_in.INPUT_ADDR.value.next = (input_addr == 32'd1023) ? 32'd0 : (input_addr + 1'b1);
    hw_in.INPUT_ADDR.value.we = input_write && hw_out.INPUT_CMD.auto_increment.value;
    hw_in.INPUT_DATA.wr_ack = input_ack;
    hw_in.INPUT_STATUS.busy.next = input_busy;
    hw_in.INPUT_STATUS.done.hwset = !reset_core && input_done;
    hw_in.INPUT_STATUS.done.hwclr = soft_reset || input_start;
    hw_in.INPUT_STATUS.remaining.next = input_remaining;
    hw_in.FIFO_STATUS.available.next = result_available;
    hw_in.FIFO_STATUS.blocked.next = result_blocked;
    hw_in.FIFO_STATUS.frames.next = result_frames;
    hw_in.FIFO_STATUS.words.next = result_words;
    hw_in.RESULT_FORMAT.is_power.next = result_is_power;
  end

  speech_registers registers (
    .i_clk                       ( i_clk ),
    .i_srst                      ( srst ),
    .i_avalon_read               ( i_avs_read && bus_enabled ),
    .i_avalon_write              ( i_avs_write && bus_enabled ),
    .o_avalon_waitrequest        ( register_wait ),
    .i_avalon_address            ( i_avs_address ),
    .i_avalon_writedata          ( i_avs_writedata ),
    .i_avalon_byteenable         ( i_avs_byteenable ),
    .o_avalon_readdatavalid      ( o_avs_readdatavalid ),
    .o_avalon_writeresponsevalid (),
    .o_avalon_readdata           ( o_avs_readdata ),
    .o_avalon_response           (),
    .i_hwif                      ( hw_in ),
    .o_hwif                      ( hw_out )
  );

  speech_preprocess core (
    .i_clk(i_clk),
    .i_srst(reset_core),
    .i_input_write(input_write),
    .i_input_write_addr(input_addr[9:0]),
    .i_input_write_data(hw_out.INPUT_DATA.wr_data.pcm16),
    .o_input_write_ready(input_ready),
    .i_input_start(input_start),
    .i_input_base(input_base[9:0]),
    .i_input_length(input_length[10:0]),
    .o_input_busy(input_busy),
    .o_input_done(input_done),
    .o_input_error(input_error),
    .i_enable(hw_out.CONTROL.enable.value && !config_error && (fft_enable || fft_armed || fft_start)),
    .i_start(hw_out.CONTROL.start.value || fft_start),
    .i_continuous(hw_out.CONTROL.continuous.value && fft_enable),
    .i_frame_length(frame_length[8:0]),
    .i_frame_hop(frame_hop[8:0]),
    .i_bypass_fir(hw_out.CONTROL.bypass_fir.value),
    .i_fir_alpha(hw_out.FIR_ALPHA.value.value),
    .i_bypass_window(hw_out.CONTROL.bypass_window.value || !hw_out.WINDOW_CFG.window_enable.value),
    .i_window_type(hw_out.WINDOW_CFG.window_type.value),
    .i_window_from_ram(hw_out.WINDOW_CFG.coef_from_ram.value),
    .i_window_saturate(hw_out.WINDOW_CFG.saturation_enable.value),
    .i_fft_length(fft_length[9:0]),
    .i_zero_padding(hw_out.FFT_CFG.zero_padding.value),
    .i_fft_inverse(hw_out.FFT_CFG.inverse.value),
    .i_fft_unscaled(hw_out.FFT_CFG.scale_mode.value == 4'd1),
    .i_fft_saturate(hw_out.FFT_CFG.saturation_enable.value),
    .i_bypass_mel(hw_out.CONTROL.bypass_mel.value || !hw_out.MEL_CFG.mel_enable.value),
    .i_mel_bands(hw_out.MEL_CFG.mel_bank_num.value[6:0]),
    .i_log_enable(hw_out.MEL_CFG.log_enable.value && hw_out.NORM_CFG.log_enable.value),
    .i_mean_sub(hw_out.MEL_CFG.norm_enable.value && hw_out.NORM_CFG.mean_sub_enable.value),
    .i_var_norm(hw_out.MEL_CFG.norm_enable.value && hw_out.NORM_CFG.var_norm_enable.value),
    .i_feature_clip(hw_out.MEL_CFG.norm_enable.value && hw_out.NORM_CFG.clip_enable.value),
    .i_feature_saturate(hw_out.MEL_CFG.saturation_enable.value ||
      (hw_out.MEL_CFG.norm_enable.value && hw_out.NORM_CFG.saturation_enable.value)),
    .i_feature_shift      ( hw_out.MEL_CFG.norm_enable.value ? hw_out.NORM_CFG.output_shift.value : 4'd0 ),
    .i_window_coeff_write ( window_command && window_write_req && !window_addr_bad ),
    .i_window_coeff_read  ( window_command && window_read_req && !window_addr_bad ),
    .i_window_coeff_addr  ( window_addr[8:0] ),
    .i_window_coeff_data  ( hw_out.WINDOW_DATA.value.value[15:0] ),
    .o_window_coeff_data  ( window_coeff ),
    .o_window_coeff_valid ( window_coeff_valid ),
    .o_window_coeff_error ( window_coeff_error ),
    .i_mel_coeff_write    ( mel_command && mel_write_req && !mel_addr_bad && !mel_data_bad ),
    .i_mel_coeff_read     ( mel_command && mel_read_req && !mel_addr_bad && !mel_data_bad ),
    .i_mel_coeff_addr     ( mel_addr[9:0] ),
    .i_mel_coeff_data     ( mel_data[21:0] ),
    .o_mel_coeff_data     ( mel_coeff ),
    .o_mel_coeff_valid    ( mel_coeff_valid ),
    .o_mel_coeff_error    ( mel_coeff_error ),
    .i_result_read        ( fifo_read ),
    .i_result_index       ( result_addr[8:0] ),
    .i_result_release     ( release_frame ),
    .i_result_clear       ( clear_fifo ),
    .o_result_data        ( result_data ),
    .o_result_read_valid  ( result_read_valid ),
    .o_result_available   ( result_available ),
    .o_result_length      ( result_length ),
    .o_result_frame_id    ( result_frame_id ),
    .o_result_is_power    ( result_is_power ),
    .o_result_words       ( result_words ),
    .o_result_frames      ( result_frames ),
    .o_result_blocked     ( result_blocked ),
    .o_result_error       ( result_error ),
    .o_busy               ( core_busy ),
    .o_frame_start        ( frame_start ),
    .o_frame_done         ( frame_done ),
    .o_fft_done           ( fft_done ),
    .o_fft_error          ( fft_error ),
    .o_config_error       ( core_config_error ),
    .o_buffer_level       ( buffer_level ),
    .o_sample_accepted    ( sample_accepted ),
    .o_input_remaining    ( input_remaining ),
    .o_buffer_write_ptr   ( buffer_write_ptr ),
    .o_buffer_overflow    ( buffer_overflow ),
    .o_window_busy        ( window_busy ),
    .o_fft_busy           ( fft_busy ),
    .o_power_busy         ( power_busy ),
    .o_mel_busy           ( mel_busy ),
    .i_debug_block        ( hw_out.DEBUG_SELECT.block_select.value ),
    .i_debug_high         ( hw_out.DEBUG_SELECT.signal_select.value[0] ),
    .i_debug_signed       ( hw_out.DEBUG_SELECT.signed_view.value ),
    .o_debug_data         ( debug_data )
  );
endmodule
