module speech_normalization (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_start,
  input  logic        [6:0]  i_band_count,
  input  logic               i_mean_sub,
  input  logic               i_var_norm,
  input  logic               i_clip,
  input  logic               i_saturate,
  input  logic        [3:0]  i_shift,
  input  logic        [22:0] i_data,
  input  logic               i_valid,
  input  logic               i_last,
  output logic               o_ready,
  input  logic               i_ready,
  output logic  signed [15:0] o_data,
  output logic               o_valid,
  output logic               o_last
);
  typedef enum logic [3:0] {
    IDLE_S         = 4'd0,
    COLLECT_S      = 4'd1,
    START_MEAN_S   = 4'd2,
    WAIT_MEAN_S    = 4'd3,
    READ_VAR_S     = 4'd4,
    ADD_VAR_S      = 4'd5,
    START_VAR_S    = 4'd6,
    WAIT_VAR_S     = 4'd7,
    START_SQRT_S   = 4'd8,
    WAIT_SQRT_S    = 4'd9,
    READ_OUTPUT_S  = 4'd10,
    SCALE_OUTPUT_S = 4'd11,
    WAIT_SCALE_S   = 4'd12,
    SEND_OUTPUT_S  = 4'd13
  } state_t;

  state_t state, next_state;
  logic [6:0] band_index;
  logic [22:0] features [0:63];
  logic [22:0] feature_q;
  logic [63:0] sum;
  logic [63:0] square_sum;
  logic [22:0] mean;
  logic [31:0] deviation;
  logic [63:0] variance;

  logic last_band;
  logic signed [23:0] signed_feature;
  logic signed [23:0] delta;
  logic [47:0] squared_delta;
  logic signed [31:0] centered_feature;
  logic [31:0] absolute_feature;

  assign last_band = (band_index == i_band_count - 1'b1);
  assign signed_feature = $signed({1'b0, feature_q});
  assign delta = signed_feature - $signed({1'b0, mean});
  assign squared_delta = delta * delta;
  assign centered_feature = i_mean_sub ? delta : signed_feature;
  assign absolute_feature = centered_feature[31] ? -centered_feature : centered_feature;

  logic div_start;
  logic [63:0] dividend;
  logic [31:0] divisor;

  assign div_start = (state == START_MEAN_S) || (state == START_VAR_S) ||
    ((state == SCALE_OUTPUT_S) && i_var_norm);
  assign dividend = (state == START_MEAN_S) ? sum :
    ((state == START_VAR_S) ? square_sum : {24'd0, absolute_feature, 8'd0});
  assign divisor = (state == SCALE_OUTPUT_S) ? deviation : {25'd0, i_band_count};
  logic [63:0] quotient;
  logic div_done;
  logic [31:0] root;
  logic root_done;

  assign o_ready = !i_srst && (state == COLLECT_S);
  assign o_valid = !i_srst && (state == SEND_OUTPUT_S);
  assign o_last  = last_band;

  function [15:0] pcm_result;
    input logic signed [31:0] value;
    input logic [3:0] shift_amount;
    input logic clip, saturate;
    logic signed [31:0] shifted;
    begin
      shifted = value >>> shift_amount;
      if( clip && (shifted > 32'sd2048) )
        pcm_result = 16'h0800;
      else if( clip && (shifted < -32'sd2048) )
        pcm_result = 16'hf800;
      else if( saturate && (shifted > 32'sd32767) )
        pcm_result = 16'h7fff;
      else if( saturate && (shifted < -32'sd32768) )
        pcm_result = 16'h8000;
      else
        pcm_result = shifted[15:0];
    end
  endfunction

  speech_divider divider (
    .i_clk      ( i_clk ),
    .i_srst     ( i_srst ),
    .i_start    ( div_start ),
    .i_dividend ( dividend ),
    .i_divisor  ( divisor ),
    .o_quotient ( quotient ),
    .o_done     ( div_done )
  );

  speech_sqrt square_root (
    .i_clk   ( i_clk ),
    .i_srst  ( i_srst ),
    .i_start ( state == START_SQRT_S ),
    .i_value ( variance ),
    .o_root  ( root ),
    .o_done  ( root_done )
  );

  always_ff @( posedge i_clk ) begin
    if( i_srst )
      state <= IDLE_S;
    else
      state <= next_state;
  end

  always_comb begin
    next_state = state;
    case( state )
      IDLE_S:         next_state = ( i_start ) ? COLLECT_S : IDLE_S;
      COLLECT_S:      next_state = ( i_valid && i_last ) ? ( ( i_mean_sub || i_var_norm ) ? START_MEAN_S : READ_OUTPUT_S ) : COLLECT_S;
      START_MEAN_S:   next_state = WAIT_MEAN_S;
      WAIT_MEAN_S:    next_state = ( div_done ) ? ( i_var_norm ? READ_VAR_S : READ_OUTPUT_S ) : WAIT_MEAN_S;
      READ_VAR_S:     next_state = ADD_VAR_S;
      ADD_VAR_S:      next_state = ( last_band ) ? START_VAR_S : READ_VAR_S;
      START_VAR_S:    next_state = WAIT_VAR_S;
      WAIT_VAR_S:     next_state = ( div_done ) ? START_SQRT_S : WAIT_VAR_S;
      START_SQRT_S:   next_state = WAIT_SQRT_S;
      WAIT_SQRT_S:    next_state = ( root_done ) ? READ_OUTPUT_S : WAIT_SQRT_S;
      READ_OUTPUT_S:  next_state = SCALE_OUTPUT_S;
      SCALE_OUTPUT_S: next_state = ( i_var_norm ) ? WAIT_SCALE_S : SEND_OUTPUT_S;
      WAIT_SCALE_S:   next_state = ( div_done ) ? SEND_OUTPUT_S : WAIT_SCALE_S;
      SEND_OUTPUT_S:  next_state = ( i_ready ) ? ( last_band ? IDLE_S : READ_OUTPUT_S ) : SEND_OUTPUT_S;
      default:        next_state = IDLE_S;
    endcase
  end

  always_ff @( posedge i_clk ) begin
    if( o_ready && i_valid )
      features[band_index[5:0]] <= i_data;
    if( (state == READ_VAR_S) || (state == READ_OUTPUT_S) )
      feature_q <= features[band_index[5:0]];
  end

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin

      band_index <= 0;
      sum        <= 0;
      square_sum <= 0;
      mean       <= 0;
      deviation  <= 1;
      o_data     <= 0;
    end else begin
      case( state )
        IDLE_S: if( i_start ) begin

          band_index <= 0;
          sum        <= 0;
          square_sum <= 0;
          mean       <= 0;
        end
        COLLECT_S: if( i_valid ) begin
          sum <= sum + {41'd0, i_data};
          if( i_last ) begin
            band_index <= 0;

          end else begin
            band_index <= band_index + 1'b1;
          end
        end

        WAIT_MEAN_S: if( div_done ) begin
          mean  <= quotient[22:0];

        end

        ADD_VAR_S: begin
          square_sum <= square_sum + {16'd0, squared_delta};
          if( last_band ) begin
            band_index <= 0;

          end else begin
            band_index <= band_index + 1'b1;

          end
        end

        WAIT_VAR_S: if( div_done ) begin
          variance <= quotient;

        end

        WAIT_SQRT_S: if( root_done ) begin
          deviation <= (root == 0) ? 32'd1 : root;

        end

        SCALE_OUTPUT_S: begin
          if( !i_var_norm )
            o_data <= pcm_result(centered_feature, i_shift, 1'b0, i_saturate);
        end
        WAIT_SCALE_S: if( div_done ) begin
          o_data <= pcm_result(centered_feature[31] ? -$signed(quotient[31:0]) : $signed(quotient[31:0]),
                     i_shift, i_clip, i_saturate);

        end
        SEND_OUTPUT_S: if( i_ready ) begin
          if( !last_band )
            band_index <= band_index + 1'b1;
        end

        default: begin end
      endcase
    end
  end
endmodule
