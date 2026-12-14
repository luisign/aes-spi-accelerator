module minisoc_aes_key_exp (
  input logic clk,
  input logic rst_n,

  input logic [127:0] key_i,
  input logic key_load_i,
  output logic key_ready_o,

  // Leitura de uma chave de rodada: rk_sel_i e one-hot (rk_sel_i[k] = 1 escolhe a chave k), e rk_o mostra a chave escolhida 3 ciclos depois (RK_LAT = 3). Sem chaves prontas ou sem selecao: rk_o = 0:
  input logic [10:0] rk_sel_i,
  output logic [127:0] rk_o
);

  // Copias dos sinais de controle com muitas cargas (cada copia comanda 32 bits):
  localparam int REP = 4;
  localparam int W = 128 / REP;

  // Estado:
  logic [127:0] rk_q [11];
  logic [127:0] key_cap_q; // key_i do ciclo anterior (captura exata no ciclo do load)
  logic [127:0] w_q; // ultima chave de rodada gerada (entrada do proximo passo)
  logic [REP-1:0] ld_q; // 1 ciclo depois do key_load_i
  logic [REP-1:0] wr_q [1:10]; // one-hot: escreve rk_q[k] neste ciclo
  logic [REP-1:0] ready_q;

  // Constante de rodada pelo passo (one-hot wr_q):
  logic [7:0] rcon_w;

  always_comb begin
    rcon_w = 8'h00;
    rcon_w |= wr_q[1][0] ? 8'h01 : 8'h00;
    rcon_w |= wr_q[2][0] ? 8'h02 : 8'h00;
    rcon_w |= wr_q[3][0] ? 8'h04 : 8'h00;
    rcon_w |= wr_q[4][0] ? 8'h08 : 8'h00;
    rcon_w |= wr_q[5][0] ? 8'h10 : 8'h00;
    rcon_w |= wr_q[6][0] ? 8'h20 : 8'h00;
    rcon_w |= wr_q[7][0] ? 8'h40 : 8'h00;
    rcon_w |= wr_q[8][0] ? 8'h80 : 8'h00;
    rcon_w |= wr_q[9][0] ? 8'h1b : 8'h00;
    rcon_w |= wr_q[10][0] ? 8'h36 : 8'h00;
  end

  // Calculo combinacional da proxima chave de rodada (a partir de w_q):
  logic [31:0] rot_word;
  logic [31:0] sub_word;
  logic [31:0] t_word;
  logic [31:0] p0, p1, p2, p3;
  logic [31:0] n0, n1, n2, n3;
  logic [127:0] next_key;

  assign p0 = w_q[127:96];
  assign p1 = w_q[95:64];
  assign p2 = w_q[63:32];
  assign p3 = w_q[31:0];

  assign rot_word = {p3[23:0], p3[31:24]};

  genvar b;
  generate
    for (b = 0; b < 4; b++) begin : g_sub_word
      minisoc_aes_sbox u_sbox (
        .data_i (rot_word[8*b +: 8]),
        .data_o (sub_word[8*b +: 8])
      );
    end
  endgenerate

  assign t_word = {sub_word[31:24] ^ rcon_w, sub_word[23:0]};

  // XORs em arvore (as somas parciais de w_q ficam prontas enquanto a S-box calcula):
  assign n0 = p0 ^ t_word;
  assign n1 = (p0 ^ p1) ^ t_word;
  assign n2 = (p0 ^ p1 ^ p2) ^ t_word;
  assign n3 = (p0 ^ p1 ^ p2 ^ p3) ^ t_word;

  assign next_key = {n0, n1, n2, n3};

  // Controle:
  // load (ciclo L) -> ld_q (L+1) copia a chave para rk_q[0] e w_q
  // wr_q[1] (L+2) ... wr_q[10] (L+11) escrevem rk_q[1] ... rk_q[10]
  // ready_q sobe no fim de L+11
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ld_q <= '0;
      ready_q <= '0;
      for (int k = 1; k <= 10; k++) wr_q[k] <= '0;
    end else begin
      ld_q <= {REP{key_load_i}};

      wr_q[1] <= key_load_i ? '0 : {REP{ld_q[0]}};
      for (int k = 2; k <= 10; k++) wr_q[k] <= key_load_i ? '0 : {REP{wr_q[k-1][0]}};

      if (key_load_i) ready_q <= '0;
      else if (wr_q[10][0]) ready_q <= '1;
    end
  end

  // Armazenamento (sem reset e so e lido depois de ready_q = 1):
  always_ff @(posedge clk) begin
    key_cap_q <= key_i;

    for (int r = 0; r < REP; r++) begin
      if (ld_q[r]) w_q[W*r +: W] <= key_cap_q[W*r +: W];
      else w_q[W*r +: W] <= next_key[W*r +: W];

      if (ld_q[r]) rk_q[0][W*r +: W] <= key_cap_q[W*r +: W];
      for (int k = 1; k <= 10; k++) begin
        if (wr_q[k][r]) rk_q[k][W*r +: W] <= next_key[W*r +: W];
      end
    end
  end

  // Leitura em 3 estagios: (1) registra a selecao (copias), (2) OU parcial, (3) OU final com ready:
  logic [REP-1:0][10:0] selr_q;
  logic [127:0] part0_d, part1_d;
  logic [127:0] part0_q, part1_q;
  logic [127:0] rk_o_q;

  always_comb begin
    part0_d = '0;
    part1_d = '0;
    for (int r = 0; r < REP; r++) begin
      for (int k = 0; k <= 5; k++) begin
        part0_d[W*r +: W] |= rk_q[k][W*r +: W] & {W{selr_q[r][k]}};
      end
      for (int k = 6; k <= 10; k++) begin
        part1_d[W*r +: W] |= rk_q[k][W*r +: W] & {W{selr_q[r][k]}};
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      selr_q <= '0;
      rk_o_q <= '0;
    end else begin
      selr_q <= {REP{rk_sel_i}};
      for (int r = 0; r < REP; r++) begin
        rk_o_q[W*r +: W] <= ready_q[r] ? (part0_q[W*r +: W] | part1_q[W*r +: W]) : '0;
      end
    end
  end

  always_ff @(posedge clk) begin
    part0_q <= part0_d;
    part1_q <= part1_d;
  end

  // Saidas:
  assign key_ready_o = ready_q[0];
  assign rk_o = rk_o_q;

endmodule
