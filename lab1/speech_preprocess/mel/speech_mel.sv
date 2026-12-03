module speech_mel (
    input  wire        i_clk,
    input  wire        i_reset,
    input  wire        i_start,
    input  wire [6:0]  i_band_count,
    input  wire [3:0]  i_log_fft_length,
    input  wire [52:0] i_power,
    input  wire [8:0]  i_index,
    input  wire        i_valid,
    input  wire        i_last,
    output wire        o_ready,
    output wire        o_coeff_read,
    output wire [9:0]  o_coeff_addr,
    input  wire [21:0] i_coefficient,
    input  wire        i_ready,
    output wire [63:0] o_data,
    output wire        o_valid,
    output wire        o_last
);
    localparam [2:0] IDLE = 0, CLEAR = 1, WAIT_BIN = 2, READ_COEFF = 3,
        READ_ENERGY = 4, ADD_ENERGY = 5, READ_OUTPUT = 6, SEND_OUTPUT = 7;

    reg [2:0] state;
    reg [6:0] band_index;
    reg [8:0] bin_512;
    reg [52:0] bin_power;
    reg bin_last, slot;
    reg [63:0] energies [0:63];
    reg [63:0] energy_q;

    wire [5:0] coefficient_band = i_coefficient[21:16];
    wire [15:0] weight = i_coefficient[15:0];
    wire coefficient_used = (weight != 0) && ({1'b0, coefficient_band} < i_band_count);
    wire [68:0] weighted = bin_power * weight;
    wire last_band = (band_index == i_band_count - 1'b1);
    wire [5:0] energy_address = ((state == READ_ENERGY) || (state == ADD_ENERGY)) ?
        coefficient_band : band_index[5:0];
    wire [63:0] energy_next = (state == CLEAR) ? 64'd0 : (energy_q + {10'd0, weighted[68:15]});

    assign o_ready      = !i_reset && (state == WAIT_BIN);
    assign o_coeff_read = !i_reset && (state == READ_COEFF);
    assign o_coeff_addr = {bin_512, slot};
    assign o_data       = energy_q;
    assign o_valid      = !i_reset && (state == SEND_OUTPUT);
    assign o_last       = last_band;

    always @(posedge i_clk) begin
        if (!i_reset && ((state == CLEAR) || ((state == ADD_ENERGY) && coefficient_used)))
            energies[energy_address] <= energy_next;
        if ((state == READ_ENERGY) || (state == READ_OUTPUT))
            energy_q <= energies[energy_address];
    end

    always @(posedge i_clk) begin
        if (i_reset) begin
            state      <= IDLE;
            band_index <= 0;
        end else begin
            case (state)
                IDLE: if (i_start) begin
                    state      <= CLEAR;
                    band_index <= 0;
                end
                CLEAR: begin
                    band_index <= last_band ? 7'd0 : (band_index + 1'b1);
                    if (last_band)
                        state <= WAIT_BIN;
                end
                WAIT_BIN: if (i_valid) begin
                    bin_power <= i_power;
                    bin_last  <= i_last;
                    bin_512   <= i_index << (4'd9 - i_log_fft_length);
                    slot      <= 1'b0;
                    state     <= READ_COEFF;
                end
                READ_COEFF:  state <= READ_ENERGY;
                READ_ENERGY: state <= ADD_ENERGY;
                ADD_ENERGY: begin
                    if (!slot) begin
                        slot  <= 1'b1;
                        state <= READ_COEFF;
                    end else begin
                        state <= bin_last ? READ_OUTPUT : WAIT_BIN;
                    end
                end
                READ_OUTPUT: state <= SEND_OUTPUT;
                SEND_OUTPUT: if (i_ready) begin
                    if (last_band) begin
                        state <= IDLE;
                    end else begin
                        band_index <= band_index + 1'b1;
                        state      <= READ_OUTPUT;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
