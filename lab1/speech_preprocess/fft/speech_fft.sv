module speech_fft (
    input  wire               i_clk,
    input  wire               i_reset,
    input  wire               i_start,
    input  wire        [3:0]  i_log_length,
    input  wire               i_inverse,
    input  wire               i_unscaled,
    input  wire               i_saturate,
    input  wire signed [15:0] i_data,
    input  wire        [8:0]  i_index,
    input  wire               i_valid,
    input  wire               i_last,
    output wire               o_ready,
    output wire               o_idle,
    output reg                o_done,
    output reg                o_error,
    input  wire               i_ready,
    output wire signed [25:0] o_real,
    output wire signed [25:0] o_imag,
    output wire        [8:0]  o_index,
    output wire               o_valid,
    output wire               o_last
);
    localparam [3:0] IDLE = 0, LOAD = 1, READ_PAIR = 2, ROTATE = 3,
        WRITE_PAIR = 4, READ_OUTPUT = 5, SEND_OUTPUT = 6, DISCARD = 7;
    localparam signed [27:0] SAMPLE_MAX = 28'sd33554431;
    localparam signed [27:0] SAMPLE_MIN = -28'sd33554432;

    reg [3:0] state;
    reg [3:0] log_length;
    reg [3:0] stage;
    reg [8:0] group_base;
    reg [8:0] offset;
    reg [8:0] load_index;
    reg [8:0] output_index;
    reg inverse, unscaled, saturate;

    // Each butterfly crosses banks. A and B differ in exactly one address bit.
    reg [51:0] even_bank [0:255];
    reg [51:0] odd_bank [0:255];
    reg [35:0] twiddles [0:255];
    reg [51:0] even_word, odd_word;
    reg [35:0] twiddle;
    reg signed [26:0] rotated_real, rotated_imag;
    initial $readmemh("fft/fft_twiddles.mem", twiddles);

    wire [9:0] fft_length = 10'd1 << log_length;
    wire [8:0] half_span = 9'd1 << stage;
    wire [8:0] a_index = group_base + offset;
    wire [8:0] b_index = a_index + half_span;
    wire [9:0] next_group = {1'b0, group_base} + ({1'b0, half_span} << 1);
    wire [7:0] twiddle_index = offset[7:0] << (4'd8 - stage);
    wire expected_last = ({1'b0, load_index} == fft_length - 1'b1);
    wire load_ok = (load_index == i_index) && (i_last == expected_last);
    wire [8:0] load_addr = reverse_bits(load_index) >> (4'd9 - log_length);

    wire [8:0] port_a_addr = (state == LOAD) ? load_addr :
        (((state == READ_OUTPUT) || (state == SEND_OUTPUT)) ? output_index : a_index);
    wire parity_a = ^port_a_addr;
    wire [51:0] word_a = parity_a ? odd_word : even_word;
    wire [51:0] word_b = parity_a ? even_word : odd_word;
    wire signed [25:0] a_real = word_a[51:26];
    wire signed [25:0] a_imag = word_a[25:0];
    wire signed [25:0] b_real = word_b[51:26];
    wire signed [25:0] b_imag = word_b[25:0];
    wire signed [17:0] tw_real = twiddle[35:18];
    wire signed [17:0] stored_imag = twiddle[17:0];
    wire signed [17:0] tw_imag = inverse ? -stored_imag : stored_imag;
    wire signed [43:0] rr = b_real * tw_real;
    wire signed [43:0] ii = b_imag * tw_imag;
    wire signed [43:0] ri = b_real * tw_imag;
    wire signed [43:0] ir = b_imag * tw_real;
    wire signed [44:0] real_product = rr - ii;
    wire signed [44:0] imag_product = ri + ir;
    wire signed [27:0] sum_real = a_real + rotated_real;
    wire signed [27:0] sum_imag = a_imag + rotated_imag;
    wire signed [27:0] diff_real = a_real - rotated_real;
    wire signed [27:0] diff_imag = a_imag - rotated_imag;

    assign o_idle  = (state == IDLE);
    assign o_ready = !i_reset && ((state == LOAD) || (state == DISCARD));
    assign o_valid = !i_reset && (state == SEND_OUTPUT);
    assign o_real  = word_a[51:26];
    assign o_imag  = word_a[25:0];
    assign o_index = output_index;
    assign o_last  = (output_index == fft_length[9:1]);

    function [8:0] reverse_bits;
        input [8:0] value;
        integer bit_index;
        begin
            for (bit_index = 0; bit_index < 9; bit_index = bit_index + 1)
                reverse_bits[bit_index] = value[8 - bit_index];
        end
    endfunction

    function [25:0] stage_value;
        input signed [27:0] value;
        input use_unscaled;
        input use_saturation;
        reg signed [27:0] scaled;
        begin
            scaled = use_unscaled ? value : (value >>> 1);
            if (use_saturation && (scaled > SAMPLE_MAX))
                stage_value = SAMPLE_MAX[25:0];
            else if (use_saturation && (scaled < SAMPLE_MIN))
                stage_value = SAMPLE_MIN[25:0];
            else
                stage_value = scaled[25:0];
        end
    endfunction

    wire write_load = (state == LOAD) && i_valid && load_ok && !i_reset;
    wire write_pair = (state == WRITE_PAIR) && !i_reset;
    wire pair_access = (state == READ_PAIR) || (state == ROTATE) || (state == WRITE_PAIR);
    wire [7:0] even_addr = (pair_access && parity_a) ? b_index[8:1] : port_a_addr[8:1];
    wire [7:0] odd_addr = (pair_access && !parity_a) ? b_index[8:1] : port_a_addr[8:1];
    wire [51:0] data_a = write_load ? {{10{i_data[15]}}, i_data, 26'd0} :
        {stage_value(sum_real, unscaled, saturate), stage_value(sum_imag, unscaled, saturate)};
    wire [51:0] data_b = {stage_value(diff_real, unscaled, saturate), stage_value(diff_imag, unscaled, saturate)};
    wire [51:0] even_data = parity_a ? data_b : data_a;
    wire [51:0] odd_data = parity_a ? data_a : data_b;

    always @(posedge i_clk) begin
        if (write_pair || (write_load && !parity_a))
            even_bank[even_addr] <= even_data;
        even_word <= even_bank[even_addr];
    end

    always @(posedge i_clk) begin
        if (write_pair || (write_load && parity_a))
            odd_bank[odd_addr] <= odd_data;
        odd_word <= odd_bank[odd_addr];
    end

    always @(posedge i_clk) begin
        if (state == READ_PAIR)
            twiddle <= twiddles[twiddle_index];
        if (state == ROTATE) begin
            rotated_real <= real_product[42:16];
            rotated_imag <= imag_product[42:16];
        end
    end

    always @(posedge i_clk) begin
        if (i_reset) begin
            state        <= IDLE;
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
            case (state)
                IDLE: if (i_start) begin
                    log_length <= i_log_length;
                    inverse    <= i_inverse;
                    unscaled   <= i_unscaled;
                    saturate   <= i_saturate;
                    load_index <= 0;
                    state      <= LOAD;
                end
                LOAD: if (i_valid) begin
                    if (!load_ok) begin
                        o_error <= 1'b1;
                        state <= i_last ? IDLE : DISCARD;
                    end else if (i_last) begin
                        stage      <= 0;
                        group_base <= 0;
                        offset     <= 0;
                        state      <= READ_PAIR;
                    end else begin
                        load_index <= load_index + 1'b1;
                    end
                end
                READ_PAIR: state <= ROTATE;
                ROTATE:    state <= WRITE_PAIR;
                WRITE_PAIR: begin
                    state <= READ_PAIR;
                    if (offset == half_span - 1'b1) begin
                        offset <= 0;
                        if (next_group == fft_length) begin
                            group_base <= 0;
                            if (stage + 1'b1 == log_length) begin
                                output_index <= 0;
                                o_done       <= 1'b1;
                                state        <= READ_OUTPUT;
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
                READ_OUTPUT: state <= SEND_OUTPUT;
                SEND_OUTPUT: if (i_ready) begin
                    if (o_last)
                        state <= IDLE;
                    else begin
                        output_index <= output_index + 1'b1;
                        state <= READ_OUTPUT;
                    end
                end
                DISCARD: if (i_valid && i_last) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
