module speech_mel (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_start,
  input  logic        [6:0]  i_band_count,
  input  logic        [3:0]  i_log_fft_length,
  input  logic        [52:0] i_power,
  input  logic        [8:0]  i_index,
  input  logic               i_valid,
  input  logic               i_last,
  output logic               o_ready,
  output logic               o_coeff_read,
  output logic        [9:0]  o_coeff_addr,
  input  logic        [21:0] i_coefficient,
  input  logic               i_ready,
  output logic        [63:0] o_data,
  output logic               o_valid,
  output logic               o_last
);
  typedef enum logic [2:0] {
    IDLE_S        = 3'd0,
    CLEAR_S       = 3'd1,
    WAIT_BIN_S    = 3'd2,
    READ_COEFF_S  = 3'd3,
    READ_ENERGY_S = 3'd4,
    ADD_ENERGY_S  = 3'd5,
    READ_OUTPUT_S = 3'd6,
    SEND_OUTPUT_S = 3'd7
  } state_t;

  state_t state, next_state;
  logic [6:0] band_index;
  logic [8:0] bin_512;
  logic [52:0] bin_power;
  logic bin_last, slot;
  logic [63:0] energies [0:63];
  logic [63:0] energy_q;

  logic [5:0] coefficient_band;
  logic [15:0] weight;
  logic coefficient_used;
  logic [68:0] weighted;
  logic last_band;
  logic [5:0] energy_address;
  logic [63:0] energy_next;

  assign coefficient_band = i_coefficient[21:16];
  assign weight = i_coefficient[15:0];
  assign coefficient_used = (weight != 0) && ({1'b0, coefficient_band} < i_band_count);
  assign weighted = bin_power * weight;
  assign last_band = (band_index == i_band_count - 1'b1);
  assign energy_address = ((state == READ_ENERGY_S) || (state == ADD_ENERGY_S)) ?
    coefficient_band : band_index[5:0];
  assign energy_next = (state == CLEAR_S) ? 64'd0 : (energy_q + {10'd0, weighted[68:15]});

  assign o_ready      = !i_srst && (state == WAIT_BIN_S);
  assign o_coeff_read = !i_srst && (state == READ_COEFF_S);
  assign o_coeff_addr = {bin_512, slot};
  assign o_data       = energy_q;
  assign o_valid      = !i_srst && (state == SEND_OUTPUT_S);
  assign o_last       = last_band;

  always_ff @( posedge i_clk ) begin
    if( i_srst )
      state <= IDLE_S;
    else
      state <= next_state;
  end

  always_comb begin
    next_state = state;
    case( state )
      IDLE_S:        next_state = ( i_start ) ? CLEAR_S : IDLE_S;
      CLEAR_S:       next_state = ( last_band ) ? WAIT_BIN_S : CLEAR_S;
      WAIT_BIN_S:    next_state = ( i_valid ) ? READ_COEFF_S : WAIT_BIN_S;
      READ_COEFF_S:  next_state = READ_ENERGY_S;
      READ_ENERGY_S: next_state = ADD_ENERGY_S;
      ADD_ENERGY_S:  next_state = ( !slot ) ? READ_COEFF_S : ( bin_last ? READ_OUTPUT_S : WAIT_BIN_S );
      READ_OUTPUT_S: next_state = SEND_OUTPUT_S;
      SEND_OUTPUT_S: next_state = ( i_ready ) ? ( last_band ? IDLE_S : READ_OUTPUT_S ) : SEND_OUTPUT_S;
      default:       next_state = IDLE_S;
    endcase
  end

  always_ff @( posedge i_clk ) begin
    if( !i_srst && ((state == CLEAR_S) || ((state == ADD_ENERGY_S) && coefficient_used)) )
      energies[energy_address] <= energy_next;
    if( (state == READ_ENERGY_S) || (state == READ_OUTPUT_S) )
      energy_q <= energies[energy_address];
  end

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin

      band_index <= 0;
    end else begin
      case( state )
        IDLE_S: if( i_start ) begin

          band_index <= 0;
        end
        CLEAR_S: begin
          band_index <= last_band ? 7'd0 : (band_index + 1'b1);
        end
        WAIT_BIN_S: if( i_valid ) begin
          bin_power <= i_power;
          bin_last  <= i_last;
          bin_512   <= i_index << (4'd9 - i_log_fft_length);
          slot      <= 1'b0;

        end


        ADD_ENERGY_S: begin
          if( !slot )
            slot <= 1'b1;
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
