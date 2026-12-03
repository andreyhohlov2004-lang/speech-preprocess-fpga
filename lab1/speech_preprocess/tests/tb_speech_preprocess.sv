`timescale 1ns / 1ps

module tb_speech_preprocess;
    reg clk = 0;
    always #10 clk = ~clk;
    reg reset = 1;
    reg enable = 0, start = 0, continuous = 0;
    reg input_write = 0, input_start = 0;
    reg [9:0] input_addr = 0, input_base = 0;
    reg [10:0] input_length = 0;
    reg signed [15:0] input_data = 0;
    reg [8:0] frame_length = 400, frame_hop = 160;
    reg [9:0] fft_length = 512;
    reg bypass = 0, zero_padding = 1;
    reg window_write = 0, window_read = 0;
    reg [8:0] window_addr = 0;
    reg signed [15:0] window_data = 0;
    reg mel_write = 0, mel_read = 0;
    reg [9:0] mel_addr = 0;
    reg [21:0] mel_data = 0;
    reg result_read = 0, result_release = 0;
    reg [8:0] result_index = 0;

    wire input_write_ready, input_error;
    wire result_read_valid, result_available, result_is_power, result_blocked, result_error;
    wire window_valid, window_error, mel_valid, mel_error, fft_error, config_error;
    wire [15:0] result_data, window_read_data;
    wire [21:0] mel_read_data;
    wire [8:0] result_length;
    wire [31:0] result_frame_id;
    wire [4:0] result_frames;
    reg [15:0] default_features [0:39];

    speech_preprocess dut (
        .i_clk(clk), .i_reset(reset), .i_input_write(input_write), .i_input_write_addr(input_addr),
        .i_input_write_data(input_data), .o_input_write_ready(input_write_ready), .i_input_start(input_start),
        .i_input_base(input_base), .i_input_length(input_length), .o_input_busy(), .o_input_done(),
        .o_input_error(input_error), .i_enable(enable), .i_start(start), .i_continuous(continuous),
        .i_frame_length(frame_length), .i_frame_hop(frame_hop), .i_bypass_fir(bypass), .i_fir_alpha(16'h7c29),
        .i_bypass_window(bypass), .i_window_type(2'b01), .i_window_from_ram(1'b0), .i_window_saturate(1'b1),
        .i_fft_length(fft_length), .i_zero_padding(zero_padding), .i_fft_inverse(1'b0), .i_fft_unscaled(1'b0),
        .i_fft_saturate(1'b1), .i_bypass_mel(bypass), .i_mel_bands(7'd40), .i_log_enable(1'b1),
        .i_mean_sub(1'b1), .i_var_norm(1'b1), .i_feature_clip(1'b1), .i_feature_saturate(1'b1), .i_feature_shift(4'd0),
        .i_window_coeff_write(window_write), .i_window_coeff_read(window_read), .i_window_coeff_addr(window_addr),
        .i_window_coeff_data(window_data), .o_window_coeff_data(window_read_data), .o_window_coeff_valid(window_valid),
        .o_window_coeff_error(window_error), .i_mel_coeff_write(mel_write), .i_mel_coeff_read(mel_read),
        .i_mel_coeff_addr(mel_addr), .i_mel_coeff_data(mel_data), .o_mel_coeff_data(mel_read_data),
        .o_mel_coeff_valid(mel_valid), .o_mel_coeff_error(mel_error), .i_result_read(result_read),
        .i_result_index(result_index), .i_result_release(result_release), .i_result_clear(1'b0),
        .o_result_data(result_data), .o_result_read_valid(result_read_valid), .o_result_available(result_available),
        .o_result_length(result_length), .o_result_frame_id(result_frame_id), .o_result_is_power(result_is_power),
        .o_result_words(), .o_result_frames(result_frames), .o_result_blocked(result_blocked), .o_result_error(result_error),
        .o_busy(), .o_frame_start(), .o_frame_done(), .o_fft_done(), .o_fft_error(fft_error),
        .o_config_error(config_error), .o_buffer_level()
    );

    task check;
        input condition;
        input [8*100-1:0] message;
        begin
            if (condition !== 1'b1) begin
                $display("FAIL at %0t: %0s", $time, message);
                $stop;
            end
        end
    endtask

    task restart;
        input [8:0] length;
        input [8:0] hop;
        input [9:0] fft_size;
        input skip_window_mel_fir;
        begin
            @(negedge clk);
            reset = 1;
            enable = 0;
            frame_length = length;
            frame_hop = hop;
            fft_length = fft_size;
            bypass = skip_window_mel_fir;
            zero_padding = ({1'b0, length} != fft_size);
            @(negedge clk);
            reset = 0;
        end
    endtask

    task write_sample;
        input [9:0] address;
        input signed [15:0] value;
        begin
            @(negedge clk);
            check(input_write_ready, "input RAM write ready");
            input_addr = address;
            input_data = value;
            input_write = 1;
            @(negedge clk);
            input_write = 0;
        end
    endtask

    task start_processing;
        input [9:0] first;
        input [10:0] length;
        input continuous_mode;
        begin
            @(negedge clk);
            input_base = first;
            input_length = length;
            enable = 1;
            continuous = continuous_mode;
            start = !continuous_mode;
            input_start = 1;
            @(negedge clk);
            start = 0;
            input_start = 0;
        end
    endtask

    task wait_result;
        integer cycles;
        begin
            for (cycles = 0; cycles < 20000 && !result_available; cycles = cycles + 1)
                @(negedge clk);
            check(result_available, "FIFO result timeout");
        end
    endtask

    task expect_result;
        input [8:0] index;
        input [15:0] expected;
        begin
            @(negedge clk);
            result_index = index;
            result_read = 1;
            @(posedge clk);
            #1;
            if (result_read_valid !== 1'b1 || result_data !== expected) begin
                $display("FAIL frame=%0d index=%0d expected=%h actual=%h", result_frame_id, index, expected, result_data);
                $stop;
            end
            @(negedge clk);
            result_read = 0;
        end
    endtask

    task release_result;
        begin
            @(negedge clk);
            result_release = 1;
            @(negedge clk);
            result_release = 0;
        end
    endtask

    always @(posedge clk)
        if (!reset)
            check(!input_error && !result_error && !fft_error && !config_error, "unexpected pipeline or memory error");

    integer frame, index, n, value;

    initial begin
        $readmemh("tests/default_features.mem", default_features);
        repeat (3) @(negedge clk);

        restart(8, 8, 8, 1);
        for (n = 0; n < 32; n = n + 1) begin
            if (n < 8)
                value = (n == 0) ? 8 : 0;
            else if (n < 16)
                value = (n % 2) ? -8 : 8;
            else if (n < 24)
                value = (n % 4 == 0) ? 16 : ((n % 4 == 2) ? -16 : 0);
            else
                value = (n % 4 == 1) ? 16 : ((n % 4 == 3) ? -16 : 0);
            write_sample(13 + n, value);
        end
        start_processing(13, 32, 1);
        for (frame = 0; frame < 4; frame = frame + 1) begin
            wait_result;
            check(result_length == 5 && result_frame_id == frame && result_is_power, "power frame metadata");
            for (index = 4; index >= 0; index = index - 1) begin
                value = (frame == 0) ? 1 :
                    (((frame == 1 && index == 4) || (frame >= 2 && index == 2)) ? 64 : 0);
                expect_result(index, value);
            end
            release_result;
        end
        check(!result_available, "four frames released");
        $display("PASS direct RAM, FFT power and indexed FIFO reads");

        restart(2, 2, 2, 1);
        for (n = 0; n < 40; n = n + 1)
            write_sample(n, n / 2);
        start_processing(0, 40, 1);
        repeat (1000) @(negedge clk);
        check(result_frames == 16 && result_blocked, "FIFO applies backpressure");
        for (frame = 0; frame < 20; frame = frame + 1) begin
            wait_result;
            check(result_length == 2 && result_frame_id == frame, "FIFO order after backpressure");
            expect_result(0, frame * frame);
            expect_result(1, 0);
            release_result;
        end
        check(!result_available, "20 frames released");
        $display("PASS FIFO backpressure and 20 frames in order");

        restart(400, 160, 512, 0);
        @(negedge clk);
        window_addr = 17;
        window_data = 16'h4000;
        window_write = 1;
        mel_addr = 513;
        mel_data = 22'h3f4000;
        mel_write = 1;
        @(negedge clk);
        window_write = 0;
        mel_write = 0;
        window_read = 1;
        mel_read = 1;
        @(posedge clk);
        #1;
        check(window_valid && !window_error && window_read_data == 16'h4000, "window RAM readback");
        check(mel_valid && !mel_error && mel_read_data == 22'h3f4000, "Mel RAM readback");
        @(negedge clk);
        window_read = 0;
        mel_read = 0;
        mel_data = 0;
        mel_write = 1;
        @(negedge clk);
        mel_write = 0;

        for (n = 0; n < 400; n = n + 1)
            write_sample(n, (n % 37) * 113 - 2000);
        start_processing(0, 400, 0);
        wait_result;
        check(result_length == 40 && !result_is_power, "feature vector metadata");
        for (index = 0; index < 40; index = index + 1)
            expect_result(index, default_features[index]);
        release_result;
        check(!result_available, "feature vector released");
        $display("PASS all 40 fixed-point features after FIR, Hamming and FFT512");
        $display("PASS speech_preprocess without a bus adapter");
        $finish;
    end
endmodule
