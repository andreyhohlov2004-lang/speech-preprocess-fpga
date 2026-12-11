module speech_mel_coefficients (
  input  logic               i_clk,
  input  logic               i_read,
  input  logic        [9:0]  i_address,
  output logic        [21:0] o_coefficient,
  input  logic               i_host_write,
  input  logic               i_host_read,
  input  logic        [9:0]  i_host_address,
  input  logic        [21:0] i_host_data,
  output logic        [21:0] o_host_data
);
  // A triangular bank has at most two nonzero contributions per FFT bin.
  logic [23:0] coefficients [0:513];
  logic [21:0] read_word;
  logic [9:0] address;

  assign address = (i_host_write || i_host_read) ? i_host_address : i_address;
  initial $readmemh("mel/mel_coefficients.mem", coefficients);

  assign o_coefficient = read_word;
  assign o_host_data   = read_word;

  always_ff @( posedge i_clk ) begin
    if( i_host_write )
      coefficients[address] <= {2'd0, i_host_data};
    if( i_read || i_host_read )
      read_word <= coefficients[address][21:0];
  end
endmodule
