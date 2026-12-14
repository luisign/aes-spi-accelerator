module minisoc_spi #(
  parameter logic [31:0] VERSION_VALUE = 32'h0001_0000 // v1.0.0
) (
  input logic clk, // clock (2 GHz)
  input logic rst_n,

  // Interface SPI:
  input logic spi_sclk,
  input logic spi_cs_n,
  input logic spi_mosi,
  output logic spi_miso,

  // Configuracao do AES (dominio do clk):
  output logic [127:0] cfg_key_o, // {KEY0, KEY1, KEY2, KEY3}
  output logic [127:0] cfg_iv_o, // {IV0, IV1, IV2, IV3}
  output logic [63:0] cfg_counter_o, // {COUNTER_HI, COUNTER_LO}
  output logic [31:0] cfg_num_blocks_o,
  output logic [2:0] cfg_mode_o,
  output logic cfg_decrypt_o,
  output logic aes_start_o, // pulso de 1 ciclo de clk
  output logic start_tog_o, // toggle de START (clk -> sys_clk): inverte a cada START, volta a 0 sem PLL_LOCKED

  // Controle do sistema (dominio do clk):
  output logic mem_sel_aes_o,
  output logic pll_enable_o,
  output logic [1:0] pll_div_sel_o,

  // Status (dominio do clk):
  input logic aes_busy_i,
  input logic aes_done_i,
  input logic aes_error_i,
  input logic [8:0] aes_blocks_gray_i, // contador de blocos em codigo Gray (dominio sys_clk)
  input logic pll_locked_i
);

  // Mapa de enderecos (secao 6):
  localparam logic [5:0] ADDR_KEY0 = 6'h00;
  localparam logic [5:0] ADDR_KEY1 = 6'h01;
  localparam logic [5:0] ADDR_KEY2 = 6'h02;
  localparam logic [5:0] ADDR_KEY3 = 6'h03;
  localparam logic [5:0] ADDR_IV0 = 6'h04;
  localparam logic [5:0] ADDR_IV1 = 6'h05;
  localparam logic [5:0] ADDR_IV2 = 6'h06;
  localparam logic [5:0] ADDR_IV3 = 6'h07;
  localparam logic [5:0] ADDR_COUNTER_HI = 6'h08;
  localparam logic [5:0] ADDR_COUNTER_LO = 6'h09;
  localparam logic [5:0] ADDR_NUM_BLOCKS = 6'h0A;
  localparam logic [5:0] ADDR_AES_CTRL = 6'h0B;
  localparam logic [5:0] ADDR_AES_STATUS = 6'h0C;
  localparam logic [5:0] ADDR_VERSION = 6'h0D;
  localparam logic [5:0] ADDR_SYS_CTRL = 6'h0E;
  localparam logic [5:0] ADDR_SYS_STATUS = 6'h0F;
  localparam logic [5:0] ADDR_NOP = 6'h3F;

  // Dominio spi_sclk: recepcao serial e saida MISO:
  logic [39:0] rx_shift_q; // deslocador de entrada
  logic [5:0] bit_cnt_q; // bordas de subida recebidas neste frame (0 a 40)
  logic [39:0] frame_hold_q; // ultimo frame completo
  logic frame_tog_q; // inverte a cada frame completo
  logic [31:0] rd_hold_q; // instantaneo do registrador lido (escrito em clk)

  // Contador de bits e deslocador:
  always_ff @(posedge spi_sclk or negedge rst_n or posedge spi_cs_n) begin
    if (!rst_n) begin
      bit_cnt_q <= 6'd0;
      rx_shift_q <= 40'd0;
    end else if (spi_cs_n) begin
      bit_cnt_q <= 6'd0;
    end else if (bit_cnt_q < 6'd40) begin
      rx_shift_q <= {rx_shift_q[38:0], spi_mosi};
      bit_cnt_q <= bit_cnt_q + 6'd1;
    end
  end

  // Frame completo: no bit 40, guarda o frame e inverte o toggle:
  always_ff @(posedge spi_sclk or negedge rst_n) begin
    if (!rst_n) begin
      frame_hold_q <= 40'd0;
      frame_tog_q <= 1'b0;
    end else if (!spi_cs_n && bit_cnt_q == 6'd39) begin
      frame_hold_q <= {rx_shift_q[38:0], spi_mosi};
      frame_tog_q <= ~frame_tog_q;
    end
  end

  // MISO: atualizado na borda de descida. Nos 8 primeiros bits (RWb, ADDR, RSV) vale 0 e nos 32 ultimos desloca rd_hold_q, mas so se ADDR = 0x3F (NOP):
  logic nop_q; // o frame em curso tem ADDR = NOP
  logic nop_now;

  assign nop_now = (rx_shift_q[6:1] == ADDR_NOP); // valido quando bit_cnt_q = 8

  always_ff @(negedge spi_sclk or negedge rst_n or posedge spi_cs_n) begin
    if (!rst_n) begin
      spi_miso <= 1'b0;
      nop_q <= 1'b0;
    end else if (spi_cs_n) begin
      spi_miso <= 1'b0;
      nop_q <= 1'b0;
    end else begin
      if (bit_cnt_q == 6'd8) begin
        nop_q <= nop_now;
        spi_miso <= nop_now ? rd_hold_q[31] : 1'b0;
      end else if (bit_cnt_q > 6'd8 && bit_cnt_q <= 6'd39) begin
        spi_miso <= nop_q ? rd_hold_q[6'd39 - bit_cnt_q] : 1'b0;
      end else begin
        spi_miso <= 1'b0;
      end
    end
  end

  // Dominio do clk: sincronizacao do toggle e banco de registradores.
  // A 2 GHz so cabem 1 a 2 portas por estagio, entao o frame e processado em estagios (pipeline):
  // S1: copia do frame | S2: pre-decodificacao | S3: selecao one-hot | S4: escrita/leitura parcial | S5: rd_hold_q
  // O frame_hold_q fica estavel por pelo menos 40 bordas de spi_sclk, entao os dados podem ser copiados sem enable.
  logic tog_s1_q, tog_s2_q, tog_s3_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tog_s1_q <= 1'b0;
      tog_s2_q <= 1'b0;
      tog_s3_q <= 1'b0;
    end else begin
      tog_s1_q <= frame_tog_q;
      tog_s2_q <= tog_s1_q;
      tog_s3_q <= tog_s2_q;
    end
  end

  // Contador de blocos: vem em Gray do dominio sys_clk. Sincronizacao com 2 registradores e conversao Gray -> binario em 4 estagios
  // (XOR-prefixo: bin[i] = XOR de gray[8:i], com 1 XOR por estagio, pois a 2 GHz so cabem 1 a 2 portas por ciclo):
  logic [8:0] gray_s1_q, gray_s2_q;
  logic [8:0] blk_p1_q, blk_p2_q, blk_p3_q;
  logic [8:0] blocks_done_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      gray_s1_q <= 9'd0;
      gray_s2_q <= 9'd0;
      blk_p1_q <= 9'd0;
      blk_p2_q <= 9'd0;
      blk_p3_q <= 9'd0;
      blocks_done_q <= 9'd0;
    end else begin
      gray_s1_q <= aes_blocks_gray_i;
      gray_s2_q <= gray_s1_q;
      blk_p1_q <= gray_s2_q ^ (gray_s2_q >> 1); // cobre 2 bits
      blk_p2_q <= blk_p1_q ^ (blk_p1_q >> 2); // cobre 4 bits
      blk_p3_q <= blk_p2_q ^ (blk_p2_q >> 4); // cobre 8 bits
      blocks_done_q <= blk_p3_q ^ (blk_p3_q >> 8); // cobre 9 bits
    end
  end

  // Registradores:
  logic [127:0] key_q;
  logic [127:0] iv_q;
  logic [31:0] counter_hi_q;
  logic [31:0] counter_lo_q;
  logic [31:0] num_blocks_q;
  logic [2:0] mode_q;
  logic decrypt_q;
  logic mem_sel_q;
  logic pll_enable_q;
  logic [1:0] pll_div_sel_q;
  logic aes_start_q;

  // S1: frame_valid (1 ciclo de clock por frame completo) e copia do frame:
  logic frame_valid_q;
  logic [39:0] fr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      frame_valid_q <= 1'b0;
      fr_q <= 40'd0;
    end else begin
      frame_valid_q <= tog_s2_q ^ tog_s3_q;
      fr_q <= frame_hold_q;
    end
  end

  // Campos do frame (em fr_q): RWb = [39], ADDR = [38:33], RSV = [32], DATA = [31:0]
  // S2: escrita/leitura validas, enderecos pre-decodificados (ADDR[5:3] e ADDR[2:0]) e dado:
  logic we_q, re_q;
  logic [7:0] hi_q, lo_q;
  logic [31:0] wdata_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q <= 1'b0;
      re_q <= 1'b0;
      hi_q <= 8'd0;
      lo_q <= 8'd0;
      wdata_q <= 32'd0;
    end else begin
      we_q <= frame_valid_q && !fr_q[39] && !fr_q[32];
      re_q <= frame_valid_q && fr_q[39] && !fr_q[32];
      for (int i = 0; i < 8; i++) begin
        hi_q[i] <= (fr_q[38:36] == 3'(i));
        lo_q[i] <= (fr_q[35:33] == 3'(i));
      end
      wdata_q <= fr_q[31:0];
    end
  end

  // S3: selecao one-hot dos 16 enderecos mapeados (0x00 a 0x0F). Os demais enderecos nao selecionam nada.
  // Leitura: rd_fire_q vale para qualquer endereco que nao seja NOP (0x3F); em endereco nao mapeado le 0.
  logic [15:0] wsel_q, rsel_q;
  logic rd_fire_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wsel_q <= 16'd0;
      rsel_q <= 16'd0;
      rd_fire_q <= 1'b0;
    end else begin
      for (int k = 0; k < 16; k++) begin
        wsel_q[k] <= we_q && hi_q[k/8] && lo_q[k%8];
        rsel_q[k] <= re_q && hi_q[k/8] && lo_q[k%8];
      end
      rd_fire_q <= re_q && !(hi_q[7] && lo_q[7]);
    end
  end

  // Fontes de leitura:
  logic [31:0] rd_src [16];

  assign rd_src[ADDR_KEY0[3:0]] = key_q[127:96];
  assign rd_src[ADDR_KEY1[3:0]] = key_q[95:64];
  assign rd_src[ADDR_KEY2[3:0]] = key_q[63:32];
  assign rd_src[ADDR_KEY3[3:0]] = key_q[31:0];
  assign rd_src[ADDR_IV0[3:0]] = iv_q[127:96];
  assign rd_src[ADDR_IV1[3:0]] = iv_q[95:64];
  assign rd_src[ADDR_IV2[3:0]] = iv_q[63:32];
  assign rd_src[ADDR_IV3[3:0]] = iv_q[31:0];
  assign rd_src[ADDR_COUNTER_HI[3:0]] = counter_hi_q;
  assign rd_src[ADDR_COUNTER_LO[3:0]] = counter_lo_q;
  assign rd_src[ADDR_NUM_BLOCKS[3:0]] = num_blocks_q;
  assign rd_src[ADDR_AES_CTRL[3:0]] = {27'd0, mode_q, decrypt_q, 1'b0}; // START le 0
  assign rd_src[ADDR_AES_STATUS[3:0]] = {20'd0, blocks_done_q, aes_error_i, aes_done_i, aes_busy_i};
  assign rd_src[ADDR_VERSION[3:0]] = VERSION_VALUE;
  assign rd_src[ADDR_SYS_CTRL[3:0]] = {28'd0, pll_div_sel_q, pll_enable_q, mem_sel_q};
  assign rd_src[ADDR_SYS_STATUS[3:0]] = {31'd0, pll_locked_i};

  // S4: escrita nos registradores e leitura parcial (4 grupos de 4 enderecos, com AND-OR):
  logic [31:0] rd_p_q [4];
  logic rd_fire2_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      key_q <= 128'd0;
      iv_q <= 128'd0;
      counter_hi_q <= 32'd0;
      counter_lo_q <= 32'd0;
      num_blocks_q <= 32'd0;
      mode_q <= 3'd0;
      decrypt_q <= 1'b0;
      mem_sel_q <= 1'b0;
      pll_enable_q <= 1'b0;
      pll_div_sel_q <= 2'd0;
      aes_start_q <= 1'b0;
      for (int g = 0; g < 4; g++) rd_p_q[g] <= 32'd0;
      rd_fire2_q <= 1'b0;
    end else begin
      aes_start_q <= 1'b0; // START e um pulso de 1 ciclo

      // Escrita (registradores somente leitura e enderecos nao mapeados sao ignorados):
      if (wsel_q[ADDR_KEY0[3:0]]) key_q[127:96] <= wdata_q;
      if (wsel_q[ADDR_KEY1[3:0]]) key_q[95:64] <= wdata_q;
      if (wsel_q[ADDR_KEY2[3:0]]) key_q[63:32] <= wdata_q;
      if (wsel_q[ADDR_KEY3[3:0]]) key_q[31:0] <= wdata_q;
      if (wsel_q[ADDR_IV0[3:0]]) iv_q[127:96] <= wdata_q;
      if (wsel_q[ADDR_IV1[3:0]]) iv_q[95:64] <= wdata_q;
      if (wsel_q[ADDR_IV2[3:0]]) iv_q[63:32] <= wdata_q;
      if (wsel_q[ADDR_IV3[3:0]]) iv_q[31:0] <= wdata_q;
      if (wsel_q[ADDR_COUNTER_HI[3:0]]) counter_hi_q <= wdata_q;
      if (wsel_q[ADDR_COUNTER_LO[3:0]]) counter_lo_q <= wdata_q;
      if (wsel_q[ADDR_NUM_BLOCKS[3:0]]) num_blocks_q <= wdata_q;
      if (wsel_q[ADDR_AES_CTRL[3:0]]) begin
        mode_q <= wdata_q[4:2];
        decrypt_q <= wdata_q[1];
        aes_start_q <= wdata_q[0] && pll_locked_i; // write-one-pulse
      end
      if (wsel_q[ADDR_SYS_CTRL[3:0]]) begin
        mem_sel_q <= wdata_q[0];
        pll_enable_q <= wdata_q[1];
        pll_div_sel_q <= wdata_q[3:2];
      end

      // Leitura parcial (cada grupo soma 4 fontes selecionadas por rsel_q):
      for (int g = 0; g < 4; g++) begin
        rd_p_q[g] <= ({32{rsel_q[4*g]}} & rd_src[4*g]) | ({32{rsel_q[4*g+1]}} & rd_src[4*g+1]) | ({32{rsel_q[4*g+2]}} & rd_src[4*g+2]) | ({32{rsel_q[4*g+3]}} & rd_src[4*g+3]);
      end
      rd_fire2_q <= rd_fire_q;
    end
  end

  // S5: pedido de leitura guarda o instantaneo para a transacao seguinte:
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rd_hold_q <= 32'd0;
    else if (rd_fire2_q) rd_hold_q <= rd_p_q[0] | rd_p_q[1] | rd_p_q[2] | rd_p_q[3];
  end

  // Toggle de START para o dominio sys_clk (fica aqui no SPI para ter fios curtos):
  logic start_tog_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) start_tog_q <= 1'b0;
    else if (!pll_locked_i) start_tog_q <= 1'b0; // sem PLL, o lado sys_clk esta em reset
    else if (aes_start_q) start_tog_q <= ~start_tog_q;
  end

  // Saidas:
  assign cfg_key_o = key_q;
  assign cfg_iv_o = iv_q;
  assign cfg_counter_o = {counter_hi_q, counter_lo_q};
  assign cfg_num_blocks_o = num_blocks_q;
  assign cfg_mode_o = mode_q;
  assign cfg_decrypt_o = decrypt_q;
  assign aes_start_o = aes_start_q;
  assign start_tog_o = start_tog_q;
  assign mem_sel_aes_o = mem_sel_q;
  assign pll_enable_o = pll_enable_q;
  assign pll_div_sel_o = pll_div_sel_q;

endmodule
