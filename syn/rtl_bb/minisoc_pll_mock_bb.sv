// minisoc_pll_mock_bb.sv (blackbox):
module minisoc_pll_mock (
  input logic clk_ref_i,
  input logic rst_n,
  input logic enable_i,
  input logic [1:0] div_sel_i,
  output logic locked_o,
  output logic sys_clk_o
);
endmodule
