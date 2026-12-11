// Adapted from lab_6/ram.sv: one host write port and one synchronous read port.
module speech_input_ram (
  input  logic               i_clk,
  input  logic               i_srst,

  input  logic               i_write,
  input  logic        [9:0]  i_write_addr,
  input  logic        [15:0] i_write_data,
  input  logic               i_start,
  input  logic        [9:0]  i_base,
  input  logic        [10:0] i_length,
  input  logic               i_ready,
  output logic  signed [15:0] o_data,
  output logic               o_valid,
  output logic               o_busy,
  output logic               o_done,
  output logic        [10:0] o_remaining
);
  logic [15:0] samples [0:1023];
  logic [9:0] read_addr;
  logic read_sample;
  logic transfer;

  assign read_sample = o_busy && !o_valid && !i_srst;
  assign transfer = o_valid && i_ready && !i_srst;

  assign o_busy = (o_remaining != 0);
  assign o_done = transfer && (o_remaining == 11'd1);

  always_ff @( posedge i_clk ) begin
    if( i_write )
      samples[i_write_addr] <= i_write_data;
    if( read_sample )
      o_data <= samples[read_addr];
  end

  always_ff @( posedge i_clk ) begin
    if( i_srst ) begin
      read_addr   <= 0;
      o_remaining <= 0;
      o_valid     <= 1'b0;
    end else if( i_start ) begin
      read_addr   <= i_base;
      o_remaining <= i_length;
      o_valid     <= 1'b0;
    end else if( transfer ) begin
      read_addr   <= read_addr + 1'b1;
      o_remaining <= o_remaining - 1'b1;
      o_valid     <= 1'b0;
    end else if( read_sample ) begin
      o_valid <= 1'b1;
    end
  end
endmodule
