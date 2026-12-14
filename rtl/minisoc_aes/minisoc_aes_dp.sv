// Atualizacao posterior a tag w08-v2.0: cada rodada agora tem 3 fases (A, B e C), uma por ciclo de clock:
// A: S-boxes (cifra: SubBytes + ShiftRows, decifra: InvShiftRows + InvSubBytes)
// B: cifra: MixColumns, decifra: AddRoundKey
// C: cifra: AddRoundKey, decifra: InvMixColumns
// A rodada 0 (AddRoundKey inicial) usa o mesmo anel de fases e a ultima rodada nao tem MixColumns/InvMixColumns.

module minisoc_aes_dp (
  input logic clk,
  input logic rst_n,

  // Chave:
  input logic [127:0] key_i,
  input logic key_load_i,
  output logic key_ready_o,

  // Bloco:
  input logic [127:0] data_i,
  input logic decrypt_i,
  input logic start_i,
  output logic busy_o,
  output logic done_o,
  output logic [127:0] data_o
);

  localparam int REP = 4;
  localparam int W = 128 / REP;

  // Controle:
  logic busy_q;
  logic done_q;
  logic ph_w_q, ph_a_q, ph_b_q, ph_c_q;
  logic dec_q;
  logic first_q; // rodada 0
  logic last_q; // rodada 10
  logic [3:0] rnd_q;
  logic [10:0] tok_q; // one-hot da chave de rodada a ler

  logic start_ok;
  logic done_d;

  assign start_ok = start_i && key_ready_o && !busy_q;
  assign done_d = ph_c_q && last_q;

  // Chaves de rodada:
  logic [127:0] rk;
  logic key_load;

  assign key_load = key_load_i && !busy_q;

  minisoc_aes_key_exp u_key_exp (
    .clk (clk),
    .rst_n (rst_n),
    .key_i (key_i),
    .key_load_i (key_load),
    .key_ready_o (key_ready_o),
    .rk_sel_i (tok_q),
    .rk_o (rk)
  );

  // Fases e contador de rodada:
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q <= 1'b0;
      done_q <= 1'b0;
      ph_w_q <= 1'b0;
      ph_a_q <= 1'b0;
      ph_b_q <= 1'b0;
      ph_c_q <= 1'b0;
      dec_q <= 1'b0;
      first_q <= 1'b0;
      last_q <= 1'b0;
      rnd_q <= 4'd0;
      tok_q <= '0;
    end else begin
      done_q <= done_d;
      ph_w_q <= start_ok;
      ph_a_q <= ph_w_q | (ph_c_q & ~last_q);
      ph_b_q <= ph_a_q;
      ph_c_q <= ph_b_q;

      if (start_ok) begin
        busy_q <= 1'b1;
        dec_q <= decrypt_i;
        first_q <= 1'b1;
        last_q <= 1'b0;
        rnd_q <= 4'd0;
        tok_q <= decrypt_i ? 11'b100_0000_0000 : 11'b000_0000_0001;
      end else begin
        if (done_d) busy_q <= 1'b0;

        if (ph_c_q) begin
          first_q <= 1'b0;
          rnd_q <= rnd_q + 4'd1;
          last_q <= (rnd_q == 4'd9);
        end

        // A chave da proxima rodada: a leitura leva 3 ciclos, entao o avanco ocorre no fim da fase A:
        if (ph_a_q) tok_q <= dec_q ? (tok_q >> 1) : (tok_q << 1);
      end
    end
  end

  // Selecoes (um ciclo antes do uso, com copias para limitar as cargas):
  logic [REP-1:0] idle_q; // din_q captura data_i
  logic [REP-1:0] xs_w_q, xs_dm_q, xs_em_q, xs_el_q, xs_h_q; // x_q
  logic [REP-1:0] ss_imc_q, ss_pass_q, ss_xor_q, ss_hold_q; // state_q

  logic busy_d;
  assign busy_d = start_ok | (busy_q & ~done_d);

  logic xs_w_d, xs_dm_d, xs_em_d, xs_el_d, xs_h_d;
  logic ss_imc_d, ss_pass_d, ss_xor_d, ss_hold_d;

  assign xs_w_d = start_ok;
  assign xs_dm_d = ph_a_q & dec_q & ~first_q;
  assign xs_em_d = ph_a_q & ~dec_q & ~first_q & ~last_q;
  assign xs_el_d = ph_a_q & ~dec_q & ~first_q & last_q;
  assign xs_h_d = ~(xs_w_d | xs_dm_d | xs_em_d | xs_el_d);

  assign ss_imc_d = ph_b_q & dec_q & ~first_q & ~last_q;
  assign ss_pass_d = ph_b_q & dec_q & last_q;
  assign ss_xor_d = ph_b_q & (first_q | ~dec_q);
  assign ss_hold_d = ~ph_b_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idle_q <= '1;
      xs_w_q <= '0;
      xs_dm_q <= '0;
      xs_em_q <= '0;
      xs_el_q <= '0;
      xs_h_q <= '1;
      ss_imc_q <= '0;
      ss_pass_q <= '0;
      ss_xor_q <= '0;
      ss_hold_q <= '1;
    end else begin
      idle_q <= {REP{~busy_d}};
      xs_w_q <= {REP{xs_w_d}};
      xs_dm_q <= {REP{xs_dm_d}};
      xs_em_q <= {REP{xs_em_d}};
      xs_el_q <= {REP{xs_el_d}};
      xs_h_q <= {REP{xs_h_d}};
      ss_imc_q <= {REP{ss_imc_d}};
      ss_pass_q <= {REP{ss_pass_d}};
      ss_xor_q <= {REP{ss_xor_d}};
      ss_hold_q <= {REP{ss_hold_d}};
    end
  end

  // Registradores de dados:
  logic [127:0] din_q; // bloco de entrada
  logic [127:0] mid_e_q; // saida das S-boxes (cifra)
  logic [127:0] mid_d_q; // saida das S-boxes inversas (decifra)
  logic [127:0] x_q; // resultado da fase B
  logic [127:0] state_q; // resultado da rodada

  // Fase A: S-boxes (caminhos separados da cifra e da decifra):
  logic [127:0] sb_out, sr_out;
  logic [127:0] isr_out, isb_out;

  minisoc_aes_sub_bytes u_sub_bytes (.state_i(state_q), .state_o(sb_out));
  minisoc_aes_shift_rows u_shift_rows (.state_i(sb_out), .state_o(sr_out));

  minisoc_aes_inv_shift_rows u_inv_shift_rows (.state_i(state_q), .state_o(isr_out));
  minisoc_aes_inv_sub_bytes u_inv_sub_bytes (.state_i(isr_out), .state_o(isb_out));

  // Fase B:
  logic [127:0] mc_out;
  logic [127:0] dark_out;
  logic [127:0] x_d;

  minisoc_aes_mix_columns u_mix_columns (.state_i(mid_e_q), .state_o(mc_out));
  minisoc_aes_add_round_key u_ark_dec (.state_i(mid_d_q), .round_key_i(rk), .state_o(dark_out));

  always_comb begin
    for (int r = 0; r < REP; r++) begin
      x_d[W*r +: W] = ({W{xs_w_q[r]}} & din_q[W*r +: W]) | ({W{xs_dm_q[r]}} & dark_out[W*r +: W]) | ({W{xs_em_q[r]}} & mc_out[W*r +: W]) | ({W{xs_el_q[r]}} & mid_e_q[W*r +: W]) | ({W{xs_h_q[r]}} & x_q[W*r +: W]);
    end
  end

  // Fase C:
  logic [127:0] imc_out;
  logic [127:0] eark_out;
  logic [127:0] state_d;

  minisoc_aes_inv_mix_columns u_inv_mix_columns (.state_i(x_q), .state_o(imc_out));
  minisoc_aes_add_round_key u_ark_enc (.state_i(x_q), .round_key_i(rk), .state_o(eark_out));

  always_comb begin
    for (int r = 0; r < REP; r++) begin
      state_d[W*r +: W] = ({W{ss_imc_q[r]}} & imc_out[W*r +: W]) | ({W{ss_pass_q[r]}} & x_q[W*r +: W]) | ({W{ss_xor_q[r]}} & eark_out[W*r +: W]) | ({W{ss_hold_q[r]}} & state_q[W*r +: W]);
    end
  end

  always_ff @(posedge clk) begin
    for (int r = 0; r < REP; r++) begin
      if (idle_q[r]) din_q[W*r +: W] <= data_i[W*r +: W];
    end
    mid_e_q <= sr_out;
    mid_d_q <= isb_out;
    x_q <= x_d;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) state_q <= '0;
    else state_q <= state_d;
  end

  // Saidas do modulo:
  assign busy_o = busy_q;
  assign done_o = done_q;
  assign data_o = state_q;

endmodule
