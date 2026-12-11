module fir_mac_fsm (
  input  logic         i_clk,
  input  logic         i_srst,

  input  logic         i_start,
  output logic         o_idle,
  output logic         o_tap_select,
  output logic         o_acc_load,
  output logic         o_acc_add,
  output logic         o_write_result
);
  typedef enum logic [1:0] {
    IDLE_S  = 2'd0,
    LOAD_S  = 2'd1,
    ADD_S   = 2'd2,
    FINAL_S = 2'd3
  } state_t;

  state_t state, next_state;

  always_ff @( posedge i_clk ) begin
    if( i_srst )
      state <= IDLE_S;
    else
      state <= next_state;
  end

  always_comb begin
    next_state = state;
    case( state )
      IDLE_S:  next_state = i_start ? LOAD_S : IDLE_S;
      LOAD_S:  next_state = ADD_S;
      ADD_S:   next_state = FINAL_S;
      FINAL_S: next_state = IDLE_S;
      default: next_state = IDLE_S;
    endcase
  end

  assign o_idle         = (state == IDLE_S);
  assign o_tap_select   = (state == ADD_S);
  assign o_acc_load     = (state == LOAD_S);
  assign o_acc_add      = (state == ADD_S);
  assign o_write_result = (state == FINAL_S);
endmodule
