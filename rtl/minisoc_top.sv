module minisoc_top #(
  parameter int SYS_RST_CYCLES = 8 // ciclos de sys_clk de reset apos o sinal de clock voltar
) (
  input logic clk,
  input logic rst_n,

  // SPI:
  input logic spi_sclk,
  input logic spi_cs_n,
  input logic spi_mosi,
  output logic spi_miso,

  // MEMORY DATA:
  input logic mem_clk,
  input logic [31:0] mem_i_data,
  input logic mem_i_wr_en,
  input logic [9:0] mem_i_addr,
  output logic [31:0] mem_o_data
);

  // Sinais internos:
  logic sys_clk, pll_locked;
  logic rst_clk_n, rst_mem_n, rst_sys_n;

  logic [127:0] cfg_key, cfg_iv;
  logic [63:0] cfg_counter;
  logic [31:0] cfg_num_blocks;
  logic [2:0] cfg_mode;
  logic cfg_decrypt, spi_start;
  logic mem_sel_aes, pll_enable;
  logic [1:0] pll_div_sel;

  logic aes_busy, aes_done, aes_error;
  logic [8:0] aes_blocks_done;
  logic [9:0] aes_addr;
  logic [31:0] aes_wdata, aes_rdata;
  logic aes_we;

  // Resets com assercao assincrona e liberacao sincrona:
  logic [1:0] rst_clk_q, rst_mem_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rst_clk_q <= 2'b00;
    else rst_clk_q <= {rst_clk_q[0], 1'b1};
  end
  assign rst_clk_n = rst_clk_q[1];

  always_ff @(posedge mem_clk or negedge rst_n) begin
    if (!rst_n) rst_mem_q <= 2'b00;
    else rst_mem_q <= {rst_mem_q[0], 1'b1};
  end
  assign rst_mem_n = rst_mem_q[1];

  // Dominio do sistema com reset ativo enquanto rst_n = 0 ou o PLL nao esta travado:
  logic rst_sys_src_n;
  logic [SYS_RST_CYCLES-1:0] rst_sys_q;

  assign rst_sys_src_n = rst_n & pll_locked;

  always_ff @(posedge sys_clk or negedge rst_sys_src_n) begin
    if (!rst_sys_src_n) rst_sys_q <= '0;
    else rst_sys_q <= {rst_sys_q[SYS_RST_CYCLES-2:0], 1'b1};
  end
  assign rst_sys_n = rst_sys_q[SYS_RST_CYCLES-1];

  // SPI (clk/spi_sclk):
  logic aes_busy_clk, aes_done_clk, aes_error_clk;
  logic [8:0] blocks_done_clk;

  minisoc_spi u_spi (
    .clk (clk),
    .rst_n (rst_clk_n),
    .spi_sclk (spi_sclk),
    .spi_cs_n (spi_cs_n),
    .spi_mosi (spi_mosi),
    .spi_miso (spi_miso),
    .cfg_key_o (cfg_key),
    .cfg_iv_o (cfg_iv),
    .cfg_counter_o (cfg_counter),
    .cfg_num_blocks_o (cfg_num_blocks),
    .cfg_mode_o (cfg_mode),
    .cfg_decrypt_o (cfg_decrypt),
    .aes_start_o (spi_start),
    .mem_sel_aes_o (mem_sel_aes),
    .pll_enable_o (pll_enable),
    .pll_div_sel_o (pll_div_sel),
    .aes_busy_i (aes_busy_clk),
    .aes_done_i (aes_done_clk),
    .aes_error_i (aes_error_clk),
    .aes_blocks_done_i (blocks_done_clk),
    .pll_locked_i (pll_locked)
  );

  // PLL:
  minisoc_pll_mock u_pll (
    .clk_ref_i (clk),
    .rst_n (rst_clk_n),
    .enable_i (pll_enable),
    .div_sel_i (pll_div_sel),
    .locked_o (pll_locked),
    .sys_clk_o (sys_clk)
  );

  // START: clk cruza para sys_clk (toggle):
  logic start_tog_q; // dominio clk
  logic start_s1_q, start_s2_q, start_s3_q; // dominio sys_clk
  logic start_sys;

  always_ff @(posedge clk or negedge rst_clk_n) begin
    if (!rst_clk_n) start_tog_q <= 1'b0;
    else if (!pll_locked) start_tog_q <= 1'b0; // sem PLL, o lado sys_clk esta em reset
    else if (spi_start) start_tog_q <= ~start_tog_q;
  end

  always_ff @(posedge sys_clk or negedge rst_sys_n) begin
    if (!rst_sys_n) begin
      start_s1_q <= 1'b0;
      start_s2_q <= 1'b0;
      start_s3_q <= 1'b0;
    end else begin
      start_s1_q <= start_tog_q;
      start_s2_q <= start_s1_q;
      start_s3_q <= start_s2_q;
    end
  end
  assign start_sys = start_s2_q ^ start_s3_q;

  // AES (sys_clk):
  minisoc_aes_top u_aes (
    .clk (sys_clk),
    .rst_n (rst_sys_n),
    .cfg_key_i (cfg_key),
    .cfg_iv_i (cfg_iv),
    .cfg_counter_i (cfg_counter),
    .cfg_num_blocks_i (cfg_num_blocks),
    .cfg_mode_i (cfg_mode),
    .cfg_decrypt_i (cfg_decrypt),
    .start_i (start_sys),
    .busy_o (aes_busy),
    .done_o (aes_done),
    .error_o (aes_error),
    .blocks_done_o (aes_blocks_done),
    .mem_addr_o (aes_addr),
    .mem_wdata_o (aes_wdata),
    .mem_we_o (aes_we),
    .mem_rdata_i (aes_rdata)
  );

  // Memoria compartilhada (mem_clk/sys_clk):
  logic ext_own_unused, aes_own_unused;

  minisoc_memory u_mem (
    .rst_n (rst_mem_n),
    .aes_rst_n (rst_sys_n),
    .mem_sel_aes_i (mem_sel_aes),
    .mem_clk (mem_clk),
    .mem_i_data (mem_i_data),
    .mem_i_wr_en (mem_i_wr_en),
    .mem_i_addr (mem_i_addr),
    .mem_o_data (mem_o_data),
    .aes_clk (sys_clk),
    .aes_addr_i (aes_addr),
    .aes_wdata_i (aes_wdata),
    .aes_we_i (aes_we),
    .aes_rdata_o (aes_rdata),
    .ext_own_o (ext_own_unused),
    .aes_own_o (aes_own_unused)
  );

  // Status: sys_clk cruza para clk:
  function automatic logic [8:0] bin2gray(input logic [8:0] b);
    return b ^ (b >> 1);
  endfunction

  function automatic logic [8:0] gray2bin(input logic [8:0] g);
    logic [8:0] b;
    b[8] = g[8];
    for (int i = 7; i >= 0; i--) b[i] = b[i+1] ^ g[i];
    return b;
  endfunction

  logic [8:0] gray_sys_q; // dominio sys_clk
  logic [8:0] gray_s1_q, gray_s2_q; // dominio clk
  logic [2:0] stat_s1_q, stat_s2_q; // error, done, busy e dominio clk

  always_ff @(posedge sys_clk or negedge rst_sys_n) begin
    if (!rst_sys_n) gray_sys_q <= '0;
    else gray_sys_q <= bin2gray(aes_blocks_done);
  end

  always_ff @(posedge clk or negedge rst_clk_n) begin
    if (!rst_clk_n) begin
      gray_s1_q <= '0;
      gray_s2_q <= '0;
      stat_s1_q <= '0;
      stat_s2_q <= '0;
    end else begin
      gray_s1_q <= gray_sys_q;
      gray_s2_q <= gray_s1_q;
      stat_s1_q <= {aes_error, aes_done, aes_busy};
      stat_s2_q <= stat_s1_q;
    end
  end

  assign blocks_done_clk = gray2bin(gray_s2_q);
  assign aes_busy_clk = stat_s2_q[0];
  assign aes_done_clk = stat_s2_q[1];
  assign aes_error_clk = stat_s2_q[2];

endmodule
