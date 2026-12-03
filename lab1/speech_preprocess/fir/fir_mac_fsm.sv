module fir_mac_fsm (
    input  wire i_clk,
    input  wire i_reset,
    input  wire i_start,
    output wire o_idle,
    output wire o_tap_select,
    output wire o_acc_load,
    output wire o_acc_add,
    output wire o_write_result
);
    localparam [1:0] IDLE_ST  = 2'd0;
    localparam [1:0] LOAD_ST  = 2'd1;
    localparam [1:0] ADD_ST   = 2'd2;
    localparam [1:0] FINAL_ST = 2'd3;

    reg [1:0] state;
    reg [1:0] next_state;

    always @(posedge i_clk) begin
        if (i_reset)
            state <= IDLE_ST;
        else
            state <= next_state;
    end

    always @* begin
        case (state)
            IDLE_ST:  next_state = i_start ? LOAD_ST : IDLE_ST;
            LOAD_ST:  next_state = ADD_ST;
            ADD_ST:   next_state = FINAL_ST;
            FINAL_ST: next_state = IDLE_ST;
            default:  next_state = IDLE_ST;
        endcase
    end

    assign o_idle         = (state == IDLE_ST);
    assign o_tap_select   = (state == ADD_ST);
    assign o_acc_load     = (state == LOAD_ST);
    assign o_acc_add      = (state == ADD_ST);
    assign o_write_result = (state == FINAL_ST);
endmodule
