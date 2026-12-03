module speech_normalization (
    input  wire               i_clk,
    input  wire               i_reset,
    input  wire               i_start,
    input  wire        [6:0]  i_band_count,
    input  wire               i_mean_sub,
    input  wire               i_var_norm,
    input  wire               i_clip,
    input  wire               i_saturate,
    input  wire        [3:0]  i_shift,
    input  wire        [22:0] i_data,
    input  wire               i_valid,
    input  wire               i_last,
    output wire               o_ready,
    input  wire               i_ready,
    output reg  signed [15:0] o_data,
    output wire               o_valid,
    output wire               o_last
);
    localparam [3:0] IDLE = 0, COLLECT = 1, START_MEAN = 2, WAIT_MEAN = 3,
        READ_VAR = 4, ADD_VAR = 5, START_VAR = 6, WAIT_VAR = 7, START_SQRT = 8,
        WAIT_SQRT = 9, READ_OUTPUT = 10, SCALE_OUTPUT = 11, WAIT_SCALE = 12, SEND_OUTPUT = 13;

    reg [3:0] state;
    reg [6:0] band_index;
    reg [22:0] features [0:63];
    reg [22:0] feature_q;
    reg [63:0] sum;
    reg [63:0] square_sum;
    reg [22:0] mean;
    reg [31:0] deviation;
    reg [63:0] variance;

    wire last_band = (band_index == i_band_count - 1'b1);
    wire signed [23:0] signed_feature = $signed({1'b0, feature_q});
    wire signed [23:0] delta = signed_feature - $signed({1'b0, mean});
    wire [47:0] squared_delta = delta * delta;
    wire signed [31:0] centered_feature = i_mean_sub ? delta : signed_feature;
    wire [31:0] absolute_feature = centered_feature[31] ? -centered_feature : centered_feature;

    wire div_start = (state == START_MEAN) || (state == START_VAR) ||
        ((state == SCALE_OUTPUT) && i_var_norm);
    wire [63:0] dividend = (state == START_MEAN) ? sum :
        ((state == START_VAR) ? square_sum : {24'd0, absolute_feature, 8'd0});
    wire [31:0] divisor = (state == SCALE_OUTPUT) ? deviation : {25'd0, i_band_count};
    wire [63:0] quotient;
    wire div_done;
    wire [31:0] root;
    wire root_done;

    assign o_ready = !i_reset && (state == COLLECT);
    assign o_valid = !i_reset && (state == SEND_OUTPUT);
    assign o_last  = last_band;

    function [15:0] pcm_result;
        input signed [31:0] value;
        input [3:0] shift_amount;
        input clip, saturate;
        reg signed [31:0] shifted;
        begin
            shifted = value >>> shift_amount;
            if (clip && (shifted > 32'sd2048))
                pcm_result = 16'h0800;
            else if (clip && (shifted < -32'sd2048))
                pcm_result = 16'hf800;
            else if (saturate && (shifted > 32'sd32767))
                pcm_result = 16'h7fff;
            else if (saturate && (shifted < -32'sd32768))
                pcm_result = 16'h8000;
            else
                pcm_result = shifted[15:0];
        end
    endfunction

    speech_divider divider (
        .i_clk(i_clk), .i_reset(i_reset), .i_start(div_start), .i_dividend(dividend),
        .i_divisor(divisor), .o_quotient(quotient), .o_done(div_done)
    );

    speech_sqrt square_root (
        .i_clk(i_clk), .i_reset(i_reset), .i_start(state == START_SQRT), .i_value(variance),
        .o_root(root), .o_done(root_done)
    );

    always @(posedge i_clk) begin
        if (o_ready && i_valid)
            features[band_index[5:0]] <= i_data;
        if ((state == READ_VAR) || (state == READ_OUTPUT))
            feature_q <= features[band_index[5:0]];
    end

    always @(posedge i_clk) begin
        if (i_reset) begin
            state      <= IDLE;
            band_index <= 0;
            sum        <= 0;
            square_sum <= 0;
            mean       <= 0;
            deviation  <= 1;
            o_data     <= 0;
        end else begin
            case (state)
                IDLE: if (i_start) begin
                    state      <= COLLECT;
                    band_index <= 0;
                    sum        <= 0;
                    square_sum <= 0;
                    mean       <= 0;
                end
                COLLECT: if (i_valid) begin
                    sum <= sum + {41'd0, i_data};
                    if (i_last) begin
                        band_index <= 0;
                        state <= (i_mean_sub || i_var_norm) ? START_MEAN : READ_OUTPUT;
                    end else begin
                        band_index <= band_index + 1'b1;
                    end
                end
                START_MEAN: state <= WAIT_MEAN;
                WAIT_MEAN: if (div_done) begin
                    mean  <= quotient[22:0];
                    state <= i_var_norm ? READ_VAR : READ_OUTPUT;
                end
                READ_VAR: state <= ADD_VAR;
                ADD_VAR: begin
                    square_sum <= square_sum + {16'd0, squared_delta};
                    if (last_band) begin
                        band_index <= 0;
                        state <= START_VAR;
                    end else begin
                        band_index <= band_index + 1'b1;
                        state <= READ_VAR;
                    end
                end
                START_VAR: state <= WAIT_VAR;
                WAIT_VAR: if (div_done) begin
                    variance <= quotient;
                    state    <= START_SQRT;
                end
                START_SQRT: state <= WAIT_SQRT;
                WAIT_SQRT: if (root_done) begin
                    deviation <= (root == 0) ? 32'd1 : root;
                    state     <= READ_OUTPUT;
                end
                READ_OUTPUT: state <= SCALE_OUTPUT;
                SCALE_OUTPUT: begin
                    if (i_var_norm) begin
                        state <= WAIT_SCALE;
                    end else begin
                        o_data <= pcm_result(centered_feature, i_shift, 1'b0, i_saturate);
                        state  <= SEND_OUTPUT;
                    end
                end
                WAIT_SCALE: if (div_done) begin
                    o_data <= pcm_result(centered_feature[31] ? -$signed(quotient[31:0]) : $signed(quotient[31:0]),
                                         i_shift, i_clip, i_saturate);
                    state <= SEND_OUTPUT;
                end
                SEND_OUTPUT: if (i_ready) begin
                    if (last_band)
                        state <= IDLE;
                    else begin
                        band_index <= band_index + 1'b1;
                        state <= READ_OUTPUT;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
