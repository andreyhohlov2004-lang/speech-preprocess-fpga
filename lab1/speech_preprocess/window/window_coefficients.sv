module window_coefficients (
    input  wire               i_clk,
    input  wire               i_reset,
    input  wire               i_frame_start,
    input  wire        [8:0]  i_frame_length,
    input  wire               i_sample_read,
    input  wire        [8:0]  i_sample_index,
    input  wire               i_sample_use_ram,
    input  wire               i_sample_use_hann,
    output wire signed [15:0] o_coefficient,

    input  wire               i_write_blocked,
    input  wire        [8:0]  i_host_addr,
    input  wire signed [15:0] i_host_data,
    input  wire               i_host_write,
    input  wire               i_host_read,
    output wire               o_host_error,
    output reg                o_host_valid,
    output reg signed [15:0] o_host_data
);
    reg signed [15:0] standard_rom [0:2449];
    reg        [27:0] phase_step_rom [0:400];
    reg signed [15:0] custom_ram   [0:399];
    reg signed [15:0] standard_coefficient;
    reg signed [15:0] custom_coefficient;
    reg use_ram;
    reg default_length;
    reg [27:0] phase_step;
    reg [27:0] phase;
    integer entry;

    initial begin
        $readmemh("window/window_rom.mem", standard_rom);
        $readmemh("window/window_phase_step.mem", phase_step_rom);
        for (entry = 0; entry < 400; entry = entry + 1)
            custom_ram[entry] = 16'sd0;
    end

    // Keep exact tables for 400 points. Other lengths use a normalized phase.
    wire [8:0] default_index = (i_sample_index < 9'd200) ?
        i_sample_index : (9'd399 - i_sample_index);
    wire [27:0] rounded_phase = phase + 28'd32768;
    wire [11:0] phase_index = rounded_phase[27:16];
    wire [11:0] normalized_index = (phase_index <= 12'd1024) ?
        phase_index : (12'd2048 - phase_index);
    wire [11:0] default_base = i_sample_use_hann ? 12'd200 : 12'd0;
    wire [11:0] normalized_base = i_sample_use_hann ? 12'd1425 : 12'd400;
    wire [11:0] rom_address = default_length ? (default_base + {3'b0, default_index}) :
        (normalized_base + normalized_index);
    wire invalid = (i_host_addr >= 9'd400) ||
        (i_host_write && (i_host_read || i_write_blocked));
    wire write_accept = i_host_write && !invalid && !i_reset;
    wire read_accept = i_host_read && !invalid && !i_reset;

    assign o_coefficient = use_ram ? custom_coefficient : standard_coefficient;
    assign o_host_error = (i_host_write || i_host_read) && invalid && !i_reset;

    always @(posedge i_clk) begin
        if (i_frame_start) begin
            default_length <= (i_frame_length == 9'd400);
            phase_step     <= phase_step_rom[i_frame_length];
            phase          <= 0;
        end else if (i_sample_read) begin
            phase <= phase + phase_step;
        end

        if (i_sample_read) begin
            use_ram              <= i_sample_use_ram;
            custom_coefficient   <= custom_ram[i_sample_index];
            standard_coefficient <= standard_rom[rom_address];
        end
        if (write_accept)
            custom_ram[i_host_addr] <= i_host_data;
        if (read_accept)
            o_host_data <= custom_ram[i_host_addr];
        o_host_valid <= read_accept;
    end
endmodule
