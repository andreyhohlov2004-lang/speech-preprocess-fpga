module speech_fft (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_start,
  input  logic        [3:0]  i_log_length,
  input  logic               i_inverse,
  input  logic               i_unscaled,
  input  logic               i_saturate,
  input  logic signed [15:0] i_data,
  input  logic        [8:0]  i_index,
  input  logic               i_valid,
  input  logic               i_last,
  output logic               o_ready,
  output logic               o_idle,
  output logic               o_done,
  output logic               o_error,
  input  logic               i_ready,
  output logic signed [25:0] o_real,
  output logic signed [25:0] o_imag,
  output logic        [8:0]  o_index,
  output logic               o_valid,
  output logic               o_last
);
  typedef enum logic [3:0] {
    IDLE_S        = 4'd0,
    LOAD_S        = 4'd1,
    READ_PAIR_S   = 4'd2,
    ROTATE_S      = 4'd3,
    WRITE_PAIR_S  = 4'd4,
    READ_OUTPUT_S = 4'd5,
    SEND_OUTPUT_S = 4'd6,
    DISCARD_S     = 4'd7
  } state_t;
  localparam signed [27:0] SAMPLE_MAX = 28'sd33554431;
  localparam signed [27:0] SAMPLE_MIN = -28'sd33554432;

  state_t state, next_state;
  logic [3:0] log_length;
  logic [3:0] stage;
  logic [8:0] group_base;
  logic [8:0] offset;
  logic [8:0] load_index;
  logic [8:0] output_index;
  logic inverse, unscaled, saturate;

  // Each butterfly crosses banks. A and B differ in exactly one address bit.
  logic [51:0] even_bank [0:255];
  logic [51:0] odd_bank [0:255];
  logic [35:0] twiddles [0:255];
  logic [51:0] even_word, odd_word;
  logic [35:0] twiddle;
  logic signed [26:0] rotated_real, rotated_imag;
  initial $readmemh("fft/fft_twiddles.mem", twiddles);

  logic [9:0] fft_length;
  logic [8:0] half_span;
  logic [8:0] a_index;
  logic [8:0] b_index;
  logic [9:0] next_group;
  logic [7:0] twiddle_index;
  logic expected_last;
  logic load_ok;
  logic [8:0] load_addr;

  assign fft_length = 10'd1 << log_length;
  assign half_span = 9'd1 << stage;
  assign a_index = group_base + offset;
  assign b_index = a_index + half_span;
  assign next_group = {1'b0, group_base} + ({1'b0, half_span} << 1);
  assign twiddle_index = offset[7:0] << (4'd8 - stage);
  assign expected_last = ({1'b0, load_index} == fft_length - 1'b1);
  assign load_ok = (load_index == i_index) && (i_last == expected_last);
  assign load_addr = reverse_bits(load_index) >> (4'd9 - log_length);

  logic [8:0] port_a_addr;
  logic parity_a;
  logic [51:0] word_a;
  logic [51:0] word_b;
  logic signed [25:0] a_real;
  logic signed [25:0] a_imag;
  logic signed [25:0] b_real;
  logic signed [25:0] b_imag;
  logic signed [17:0] tw_real;
  logic signed [17:0] stored_imag;
  logic signed [17:0] tw_imag;
  logic signed [43:0] rr;
  logic signed [43:0] ii;
  logic signed [43:0] ri;
  logic signed [43:0] ir;
  logic signed [44:0] real_product;
  logic signed [44:0] imag_product;
  logic signed [27:0] sum_real;
  logic signed [27:0] sum_imag;
  logic signed [27:0] diff_real;
  logic signed [27:0] diff_imag;

  assign port_a_addr = (state == LOAD_S) ? load_addr :
    (((state == READ_OUTPUT_S) || (state == SEND_OUTPUT_S)) ? output_index : a_index);
  assign parity_a = ^port_a_addr;
  assign word_a = parity_a ? odd_word : even_word;
  assign word_b = parity_a ? even_word : odd_word;
  assign a_real = word_a[51:26];
  assign a_imag = word_a[25:0];
  assign b_real = word_b[51:26];
  assign b_imag = word_b[25:0];
  assign tw_real = twiddle[35:18];
  assign stored_imag = twiddle[17:0];
  assign tw_imag = inverse ? -stored_imag : stored_imag;
  assign rr = b_real * tw_real;
  assign ii = b_imag * tw_imag;
  assign ri = b_real * tw_imag;
  assign ir = b_imag * tw_real;
  assign real_product = rr - ii;
  assign imag_product = ri + ir;
  assign sum_real = a_real + rotated_real;
  assign sum_imag = a_imag + rotated_imag;
  assign diff_real = a_real - rotated_real;
  assign diff_imag = a_imag - rotated_imag;

  assign o_idle  = (state == IDLE_S);
  assign o_ready = !i_srst && ((state == LOAD_S) || (state == DISCARD_S));
  assign o_valid = !i_srst && (state == SEND_OUTPUT_S);
  assign o_real  = word_a[51:26];
  assign o_imag  = word_a[25:0];
  assign o_index = output_index;
  assign o_last  = (output_index == fft_length[9:1]);

  function [8:0] reverse_bits;
    input logic [8:0] value;
    integer bit_index;
    begin
      for( bit_index = 0; bit_index < 9; bit_index = bit_index + 1 )
        reverse_bits[bit_index] = value[8 - bit_index];
    end
  endfunction

  function [25:0] stage_value;
    input logic signed [27:0] value;
    input logic use_unscaled;
    input logic use_saturation;
    logic signed [27:0] scaled;
    begin
      scaled = use_unscaled ? value : (value >>> 1);
      if( use_saturation && (scaled > SAMPLE_MAX) )
        stage_value = SAMPLE_MAX[25:0];
      else if( use_saturation && (scaled < SAMPLE_MIN) )
        stage_value = SAMPLE_MIN[25:0];
      else
        stage_value = scaled[25:0];
    end
  endfunction

  logic write_load;
  logic write_pair;
  logic pair_access;
  logic [7:0] even_addr;
  logic [7:0] odd_addr;
  logic [51:0] data_a;
  logic [51:0] data_b;
  logic [51:0] even_data;
  logic [51:0] odd_data;

  assign write_load = (state == LOAD_S) && i_valid && load_ok && !i_srst;
  assign write_pair = (state == WRITE_PAIR_S) && !i_srst;
  assign pair_access = (state == READ_PAIR_S) || (state == ROTATE_S) || (state == WRITE_PAIR_S);
  assign even_addr = (pair_access && parity_a) ? b_index[8:1] : port_a_addr[8:1];
  assign odd_addr = (pair_access && !parity_a) ? b_index[8:1] : port_a_addr[8:1];
  assign data_a = write_load ? {{10{i_data[15]}}, i_data, 26'd0} :
    {stage_value(sum_real, unscaled, saturate), stage_value(sum_imag, unscaled, saturate)};
  assign data_b = {stage_value(diff_real, unscaled, saturate), stage_value(diff_imag, unscaled, saturate)};
  assign even_data = parity_a ? data_b : data_a;
  assign odd_data = parity_a ? data_a : data_b;

  always_ff @( posedge i_clk ) begin
    if( i_srst )
      state <= IDLE_S;
    else
      state <= next_state;
  end

  always_comb begin
    next_state = state;
    case( state )
      IDLE_S: next_state = ( i_start ) ? LOAD_S : IDLE_S;
      LOAD_S: begin
        if( i_valid ) begin
          if( !load_ok )
            next_state = ( i_last ) ? IDLE_S : DISCARD_S;
          else if( i_last )
            next_state = READ_PAIR_S;
        end
      end

      READ_PAIR_S: next_state = ROTATE_S;
      ROTATE_S:    next_state = WRITE_PAIR_S;
      WRITE_PAIR_S: next_state = ( offset == half_span - 1'b1 && next_group == fft_length &&
              stage + 1'b1 == log_length ) ? READ_OUTPUT_S : READ_PAIR_S;
      READ_OUTPUT_S: next_state = SEND_OUTPUT_S;
      SEND_OUTPUT_S: next_state = ( i_ready ) ? ( o_last ? IDLE_S : READ_OUTPUT_S ) : SEND_OUTPUT_S;
      DISCARD_S:     next_state = ( i_valid && i_last ) ? IDLE_S : DISCARD_S;
      default:       next_state = IDLE_S;
    endcase
  end

  always_ff @( posedge i_clk ) begin
    if( write_pair || (write_load && !parity_a) )
      even_bank[even_addr] <= even_data;
    even_word <= even_bank[even_addr];
  end

  always_ff @( posedge i_clk ) begin
    if( write_pair || (write_load && parity_a) )
      odd_bank[odd_addr] <= odd_data;
    odd_word <= odd_bank[odd_addr];
  end

  always_ff @( posedge i_clk ) begin
    if( state == READ_PAIR_S )
      twiddle <= twiddles[twiddle_index];
    if( state == ROTATE_S ) begin
      rotated_real <= real_product[42:16];
      rotated_imag <= imag_product[42:16];
    end
  end

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin

      log_length   <= 0;
      load_index   <= 0;
      output_index <= 0;
      stage        <= 0;
      group_base   <= 0;
      offset       <= 0;
      o_done       <= 1'b0;
      o_error      <= 1'b0;
    end else begin
      o_done  <= 1'b0;
      o_error <= 1'b0;
      case( state )
        IDLE_S: if( i_start ) begin
          log_length <= i_log_length;
          inverse    <= i_inverse;
          unscaled   <= i_unscaled;
          saturate   <= i_saturate;
          load_index <= 0;

        end
        LOAD_S: if( i_valid ) begin
          if( !load_ok ) begin
            o_error <= 1'b1;

          end else if( i_last ) begin
            stage      <= 0;
            group_base <= 0;
            offset     <= 0;

          end else begin
            load_index <= load_index + 1'b1;
          end
        end


        WRITE_PAIR_S: begin

          if( offset == half_span - 1'b1 ) begin
            offset <= 0;
            if( next_group == fft_length ) begin
              group_base <= 0;
              if( stage + 1'b1 == log_length ) begin
                output_index <= 0;
                o_done       <= 1'b1;

              end else begin
                stage <= stage + 1'b1;
              end
            end else begin
              group_base <= next_group[8:0];
            end
          end else begin
            offset <= offset + 1'b1;
          end
        end

        SEND_OUTPUT_S: if( i_ready ) begin
          if( !o_last )
            output_index <= output_index + 1'b1;
        end


        default: begin end
      endcase
    end
  end
endmodule
