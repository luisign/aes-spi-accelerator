module minisoc_aes_top (
  input logic clk, // sys_clk
  input logic rst_n,

  // Configuracao (cfg) e comando:
  input logic [127:0] cfg_key_i,
  input logic [127:0] cfg_iv_i,
  input logic [63:0] cfg_counter_i,
  input logic [31:0] cfg_num_blocks_i,
  input logic [2:0] cfg_mode_i,
  input logic cfg_decrypt_i,
  input logic start_i,

  // Status:
  output logic busy_o,
  output logic done_o,
  output logic error_o,
  output logic [8:0] blocks_done_o,

  // Memoria:
  output logic [9:0] mem_addr_o,
  output logic [31:0] mem_wdata_o,
  output logic mem_we_o,
  input logic [31:0] mem_rdata_i
);

  // Modos:
  localparam logic [2:0] MODE_ECB = 3'b000;
  localparam logic [2:0] MODE_CBC = 3'b001;
  localparam logic [2:0] MODE_CTR = 3'b101;

  // Copias dos sinais de controle que comandam 128 bits (cada copia comanda 32 bits):
  localparam int REP = 4;
  localparam int W = 128 / REP;

  // Estados:
  localparam int S_IDLE = 0; // aguarda start_i e captura a configuracao
  localparam int S_CHK = 1; // calcula a validade de MODE e NUM_BLOCKS
  localparam int S_CHK2 = 2; // decide entre operar e ERROR
  localparam int S_KLD = 3; // pulso key_load_i no nucleo
  localparam int S_KWT = 4; // aguarda a expansao da chave
  localparam int S_RD = 5; // le 4 palavras
  localparam int S_PREP = 6; // prepara a entrada do nucleo
  localparam int S_CST = 7; // pulso start_i no nucleo
  localparam int S_CWT = 8; // aguarda done_o do nucleo
  localparam int S_POST = 9; // carrega a saida e atualiza o encadeamento
  localparam int S_WR = 10; // escreve 4 palavras
  localparam int S_FIN = 11; // DONE
  localparam int S_ERR = 12; // configuracao invalida
  localparam int NST = 13;

  logic [NST-1:0] st_q, st_d;
  logic [2:0] cnt_q;

  logic [127:0] key_q;
  logic [127:0] chain_q;
  logic [63:0] ctr_q;
  logic [31:0] nblk_q;
  logic dec_q;
  logic is_cbc_q;
  logic is_ctr_q;
  logic mode_ok_q;
  logic core_dec_q;

  // Copias das flags de modo:
  logic [REP-1:0] f_selblk_q; // core_in inclui blk_in
  logic [REP-1:0] f_selchain_q; // core_in inclui chain
  logic [REP-1:0] f_selctr_q; // core_in inclui o contador
  logic [REP-1:0] f_outchain_q; // saida inclui chain (CBC decifra)
  logic [REP-1:0] f_outblk_q; // saida inclui blk_in (CTR)
  logic [REP-1:0] f_chdec_q; // chain recebe blk_in (CBC decifra)

  logic [127:0] blk_in_q;
  logic [127:0] blk_out_q;
  logic [127:0] core_in_q;
  logic [127:0] m_q; // mascara da saida
  logic [7:0] blk_idx_q;

  logic busy_q;
  logic done_q;
  logic error_q;
  logic [8:0] blocks_done_q;

  // Nucleo AES (minisoc_aes_dp):
  logic core_key_load;
  logic core_key_ready;
  logic core_dec;
  logic core_start;
  logic core_busy;
  logic core_done;
  logic [127:0] core_out;

  assign core_key_load = st_q[S_KLD];
  assign core_start = st_q[S_CST];
  assign core_dec = core_dec_q;

  minisoc_aes_dp u_core (
    .clk (clk),
    .rst_n (rst_n),
    .key_i (key_q),
    .key_load_i (core_key_load),
    .key_ready_o (core_key_ready),
    .data_i (core_in_q),
    .decrypt_i (core_dec),
    .start_i (core_start),
    .busy_o (core_busy),
    .done_o (core_done),
    .data_o (core_out)
  );

  // Proximo estado:
  logic start_go;
  logic ok_q;
  logic last_q;
  logic wr_end;

  assign start_go = st_q[S_IDLE] & start_i;
  assign wr_end = st_q[S_WR] & (cnt_q == 3'd3);

  always_comb begin
    st_d = '0;
    st_d[S_IDLE] = (st_q[S_IDLE] & ~start_i) | ((st_q[S_FIN] | st_q[S_ERR]) & (cnt_q == 3'd2));
    st_d[S_CHK] = start_go;
    st_d[S_CHK2] = st_q[S_CHK];
    st_d[S_KLD] = st_q[S_CHK2] & ok_q;
    st_d[S_KWT] = st_q[S_KLD] | (st_q[S_KWT] & ~core_key_ready);
    st_d[S_RD] = (st_q[S_KWT] & core_key_ready) | (st_q[S_RD] & (cnt_q != 3'd4)) | (wr_end & ~last_q);
    st_d[S_PREP] = st_q[S_RD] & (cnt_q == 3'd4);
    st_d[S_CST] = st_q[S_PREP];
    st_d[S_CWT] = st_q[S_CST] | (st_q[S_CWT] & ~core_done);
    st_d[S_POST] = st_q[S_CWT] & core_done;
    st_d[S_WR] = st_q[S_POST] | (st_q[S_WR] & (cnt_q != 3'd3));
    st_d[S_FIN] = (wr_end & last_q) | (st_q[S_FIN] & (cnt_q != 3'd2));
    st_d[S_ERR] = (st_q[S_CHK2] & ~ok_q) | (st_q[S_ERR] & (cnt_q != 3'd2));
  end

  // Contador de ciclos dentro de RD, WR, FIN e ERR:
  logic cnt_run;
  logic cnt_clr;

  assign cnt_run = st_q[S_RD] | st_q[S_WR] | st_q[S_FIN] | st_q[S_ERR];
  assign cnt_clr = ~cnt_run | (st_q[S_RD] & (cnt_q == 3'd4)) | (st_q[S_WR] & (cnt_q == 3'd3)) | ((st_q[S_FIN] | st_q[S_ERR]) & (cnt_q == 3'd2));

  // Copias de estrobos registrados:
  logic [REP-1:0] cap_q; // = S_IDLE
  logic [REP-1:0] rd_sh_q; // desloca blk_in_q (ciclos 1 a 4 de S_RD)
  logic [REP-1:0] post_q; // = S_POST
  logic [REP-1:0] chupd_q; // = S_POST no modo CBC
  logic [REP-1:0] wr_sh_q; // = S_WR
  logic ctr_go_q; // = S_POST no modo CTR

  logic post_d;
  assign post_d = st_q[S_CWT] & core_done;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st_q <= NST'(1) << S_IDLE;
      cnt_q <= 3'd0;
      cap_q <= '1;
      rd_sh_q <= '0;
      post_q <= '0;
      chupd_q <= '0;
      wr_sh_q <= '0;
      ctr_go_q <= 1'b0;
    end else begin
      st_q <= st_d;
      cnt_q <= cnt_clr ? 3'd0 : cnt_q + 3'd1;
      cap_q <= {REP{st_d[S_IDLE]}};
      rd_sh_q <= {REP{st_q[S_RD] & (cnt_q != 3'd4)}};
      post_q <= {REP{post_d}};
      chupd_q <= {REP{post_d & is_cbc_q}};
      wr_sh_q <= {REP{st_d[S_WR]}};
      ctr_go_q <= post_d & is_ctr_q;
    end
  end

  // Captura da configuracao (enquanto em S_IDLE):
  logic cfg_is_cbc, cfg_is_ctr, cfg_mode_ok, cfg_dec;

  assign cfg_is_cbc = (cfg_mode_i == MODE_CBC);
  assign cfg_is_ctr = (cfg_mode_i == MODE_CTR);
  assign cfg_mode_ok = cfg_is_cbc | cfg_is_ctr | (cfg_mode_i == MODE_ECB);
  assign cfg_dec = cfg_decrypt_i;

  always_ff @(posedge clk) begin
    for (int r = 0; r < REP; r++) begin
      if (cap_q[r]) begin
        key_q[W*r +: W] <= cfg_key_i[W*r +: W];
        chain_q[W*r +: W] <= cfg_iv_i[W*r +: W];
        f_selblk_q[r] <= ~cfg_is_ctr;
        f_selchain_q[r] <= (cfg_is_cbc & ~cfg_dec) | cfg_is_ctr;
        f_selctr_q[r] <= cfg_is_ctr;
        f_outchain_q[r] <= cfg_is_cbc & cfg_dec;
        f_outblk_q[r] <= cfg_is_ctr;
        f_chdec_q[r] <= cfg_dec;
      end else if (chupd_q[r]) begin
        // CBC: cifra encadeia o bloco cifrado (saida) e decifra encadeia o bloco lido:
        chain_q[W*r +: W] <= f_chdec_q[r] ? blk_in_q[W*r +: W] : core_out[W*r +: W];
      end
    end

    if (cap_q[0]) begin
      nblk_q <= cfg_num_blocks_i;
      dec_q <= cfg_dec;
      is_cbc_q <= cfg_is_cbc;
      is_ctr_q <= cfg_is_ctr;
      mode_ok_q <= cfg_mode_ok;
      core_dec_q <= cfg_dec & ~cfg_is_ctr;
    end
  end

  // Validacao da configuracao (S_CHK), usada em S_CHK2:
  always_ff @(posedge clk) begin
    ok_q <= (nblk_q >= 32'd1) && (nblk_q <= 32'd256) && mode_ok_q;
  end

  // Contador do modo CTR: incrementa em segmentos de 8 bits com o carry registrado
  // (a operacao leva 8 ciclos e o proximo uso de ctr_q e 10 ciclos depois de S_POST):
  localparam int SEG_W = 8;
  localparam int NSEG = 8;

  logic [NSEG-1:0] cinc_q; // segmento i incrementa neste ciclo (se houver carry)
  logic [NSEG-1:0] ccy_q; // carry de entrada do segmento i

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cinc_q <= '0;
      ccy_q <= '0;
    end else begin
      cinc_q[0] <= ctr_go_q;
      ccy_q[0] <= 1'b1;
      for (int i = 1; i < NSEG; i++) begin
        cinc_q[i] <= cinc_q[i-1];
        ccy_q[i] <= ccy_q[i-1] & (&ctr_q[SEG_W*(i-1) +: SEG_W]);
      end
    end
  end

  always_ff @(posedge clk) begin
    for (int i = 0; i < NSEG; i++) begin
      if (cap_q[i % REP]) ctr_q[SEG_W*i +: SEG_W] <= cfg_counter_i[SEG_W*i +: SEG_W];
      else if (cinc_q[i] & ccy_q[i]) ctr_q[SEG_W*i +: SEG_W] <= ctr_q[SEG_W*i +: SEG_W] + SEG_W'(1);
    end
  end

  // Ultimo bloco da operacao (registrado em 2 passos e so e usado ao fim de S_WR):
  logic [9:0] bd_p1_q;

  always_ff @(posedge clk) begin
    bd_p1_q <= {1'b0, blocks_done_q} + 10'd1;
    last_q <= (bd_p1_q == nblk_q[9:0]);
  end

  // Leitura: desloca 32 bits por ciclo para blk_in_q (a primeira palavra termina em [127:96]):
  always_ff @(posedge clk) begin
    for (int i = 0; i < 128; i++) begin
      if (rd_sh_q[i / W]) begin
        if (i >= 32) blk_in_q[i] <= blk_in_q[i - 32];
        else blk_in_q[i] <= mem_rdata_i[i];
      end
    end
  end

  // Entrada do nucleo e mascara da saida (registradas e as fontes ficam estaveis antes do uso):
  // ECB: blk_in, CBC cifra: blk_in ^ chain, CBC decifra: blk_in e CTR: chain ^ contador
  always_ff @(posedge clk) begin
    for (int i = 0; i < 128; i++) begin
      core_in_q[i] <= (f_selblk_q[i / W] & blk_in_q[i]) ^ (f_selchain_q[i / W] & chain_q[i]) ^ ((i < 64) ? (f_selctr_q[i / W] & ctr_q[i % 64]) : 1'b0);
      m_q[i] <= (f_outchain_q[i / W] & chain_q[i]) ^ (f_outblk_q[i / W] & blk_in_q[i]);
    end
  end

  // Saida: carrega em S_POST e desloca 32 bits por ciclo em S_WR (a palavra a escrever fica em [127:96]):
  logic [127:0] blk_out_d;
  assign blk_out_d = core_out ^ m_q;

  always_ff @(posedge clk) begin
    for (int i = 0; i < 128; i++) begin
      if (post_q[i / W]) blk_out_q[i] <= blk_out_d[i];
      else if (wr_sh_q[i / W]) blk_out_q[i] <= (i >= 32) ? blk_out_q[i - 32] : 1'b0;
    end
  end

  // Status e enderecos:
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      blk_idx_q <= 8'd0;
      busy_q <= 1'b0;
      done_q <= 1'b0;
      error_q <= 1'b0;
      blocks_done_q <= 9'd0;
    end else begin
      if (start_go) begin
        blk_idx_q <= 8'd0;
        blocks_done_q <= 9'd0;
        busy_q <= 1'b1;
        done_q <= 1'b0;
        error_q <= 1'b0;
      end else begin
        if (wr_end) begin
          blocks_done_q <= blocks_done_q + 9'd1;
          blk_idx_q <= blk_idx_q + 8'd1;
        end
        // DONE e BUSY mudam no terceiro ciclo de S_FIN e de S_ERR e ERROR sobe no primeiro ciclo de S_ERR:
        if (st_q[S_ERR] && cnt_q == 3'd0) error_q <= 1'b1;
        if ((st_q[S_FIN] || st_q[S_ERR]) && cnt_q == 3'd2) begin
          done_q <= 1'b1;
          busy_q <= 1'b0;
        end
      end
    end
  end

  // Memoria:
  assign mem_addr_o = {blk_idx_q, cnt_q[1:0]};
  assign mem_we_o = st_q[S_WR];
  assign mem_wdata_o = blk_out_q[127:96];

  // Saidas de status:
  assign busy_o = busy_q;
  assign done_o = done_q;
  assign error_o = error_q;
  assign blocks_done_o = blocks_done_q;

  logic unused_core_busy;
  assign unused_core_busy = core_busy;

endmodule
