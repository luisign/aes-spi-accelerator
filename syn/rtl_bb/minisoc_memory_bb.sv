// minisoc_memory_bb.sv (blackbox):
module minisoc_memory (
  input logic rst_n,
  input logic aes_rst_n,
  input logic mem_sel_aes_i,

  input logic mem_clk,
  input logic [31:0] mem_i_data,
  input logic mem_i_wr_en,
  input logic [9:0]  mem_i_addr,
  output logic [31:0] mem_o_data,

  input logic aes_clk,
  input logic [9:0] aes_addr_i,
  input logic [31:0] aes_wdata_i,
  input logic aes_we_i,
  output logic [31:0] aes_rdata_o,

  output logic ext_own_o,
  output logic aes_own_o
);
endmodule
