module minisoc_top_tb;

  localparam int CLK_HALF = 5;
  localparam int MEM_HALF = 50;
  localparam int SCLK_HALF = 400;
  localparam int TIMEOUT_CYCLES = 6000000; // watchdog em ciclos de clk
  localparam int MAX_POLLS = 80;

  localparam logic [5:0] A_KEY0 = 6'h00, A_IV0 = 6'h04, A_CTR_HI = 6'h08, A_CTR_LO = 6'h09, A_NBLK = 6'h0A, A_AES_CTRL = 6'h0B, A_AES_ST = 6'h0C, A_VERSION = 6'h0D, A_SYS_CTRL = 6'h0E, A_SYS_ST = 6'h0F;

  // Sinais e DUT:
  logic clk, rst_n;
  logic spi_sclk, spi_cs_n, spi_mosi, spi_miso;
  logic mem_clk, mem_i_wr_en;
  logic [31:0] mem_i_data, mem_o_data;
  logic [9:0] mem_i_addr;

  minisoc_top dut (
    .clk (clk),
    .rst_n (rst_n),
    .spi_sclk (spi_sclk),
    .spi_cs_n (spi_cs_n),
    .spi_mosi (spi_mosi),
    .spi_miso (spi_miso),
    .mem_clk (mem_clk),
    .mem_i_data (mem_i_data),
    .mem_i_wr_en (mem_i_wr_en),
    .mem_i_addr (mem_i_addr),
    .mem_o_data (mem_o_data)
  );

  initial clk = 1'b0;
  initial mem_clk = 1'b0;
  always #(CLK_HALF) clk = ~clk;
  always #(MEM_HALF) mem_clk = ~mem_clk;

  // Contadores e utilitarios de verificacao:
  int errors;
  int checks;
  int dly_cnt;
  int cyc_c;
  int cyc_m;
  int wd_cnt;

  task automatic check_int(input string name, input int got, input int exp);
    checks++;
    if (got !== exp) begin
      errors++;
      $error("[FAIL] %s: obtido=%0d esperado=%0d", name, got, exp);
    end
  endtask

  task automatic check32(input string name, input logic [31:0] got, input logic [31:0] exp);
    checks++;
    if (got !== exp) begin
      errors++;
      $error("[FAIL] %s: obtido=%08h esperado=%08h", name, got, exp);
    end
  endtask

  task automatic dly(input int t);
    #(t) dly_cnt = dly_cnt + 1;
  endtask

  task automatic cyc_clk(input int n);
    repeat (n) @(negedge clk) cyc_c = cyc_c + 1;
  endtask

  task automatic cyc_mem(input int n);
    repeat (n) @(negedge mem_clk) cyc_m = cyc_m + 1;
  endtask

  // Watchdog e monitor:
  initial begin
    wd_cnt = 0;
    repeat (TIMEOUT_CYCLES) @(posedge clk) wd_cnt = wd_cnt + 1;
    $display("FAIL: watchdog: simulacao excedeu %0d ciclos de clk", TIMEOUT_CYCLES);
    $fatal(1, "minisoc_top_tb: watchdog");
  end

  int mon_sysclk;
  logic lk_prev;
  always @(negedge clk) lk_prev <= dut.pll_locked;
  always @(posedge dut.sys_clk) begin
    if (lk_prev !== 1'b1 && dut.pll_locked !== 1'b1) mon_sysclk = mon_sysclk + 1;
  end

  // Mestre SPI:
  logic [39:0] mbits;

  task automatic spi_frame(input logic rwb, input logic [5:0] addr, input logic [31:0] data);
    logic [39:0] f;
    f = {rwb, addr, 1'b0, data};
    mbits = '0;
    spi_cs_n = 1'b0;
    dly(SCLK_HALF / 2);
    for (int i = 0; i < 40; i++) begin
      spi_mosi = f[39 - i];
      dly(SCLK_HALF);
      mbits[39 - i] = spi_miso;
      spi_sclk = 1'b1;
      dly(SCLK_HALF);
      spi_sclk = 1'b0;
    end
    dly(SCLK_HALF / 2);
    spi_cs_n = 1'b1;
    dly(SCLK_HALF);
  endtask

  task automatic wr(input logic [5:0] addr, input logic [31:0] data);
    spi_frame(1'b0, addr, data);
  endtask

  logic [31:0] rv;
  task automatic rd(input logic [5:0] addr);
    spi_frame(1'b1, addr, 32'hFFFF_FFFF);
    spi_frame(1'b0, 6'h3F, 32'h0);
    rv = mbits[31:0];
  endtask

  // MEMORY DATA:
  function automatic logic [31:0] sentinel(input int a);
    logic [9:0] a10;
    a10 = a[9:0];
    return {a10, 22'h2A5A5A} ^ 32'h5A5A5A5A;
  endfunction

  logic [31:0] cfg [15]; // KEY0..3, IV0..3, CTR_HI, CTR_LO, NUM_BLOCKS, MODE, DECRYPT, EXPECT_ERROR, REGION_WORDS
  logic [31:0] in_m [1024];
  logic [31:0] exp_m [1024];
  logic [31:0] snap [1024];

  task automatic mem_load_input(input int region);
    for (int a = 0; a < 1024; a++) begin
      @(negedge mem_clk) cyc_m = cyc_m + 1;
      mem_i_addr = a[9:0];
      mem_i_data = (a < region) ? in_m[a] : sentinel(a);
      mem_i_wr_en = 1'b1;
    end
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    mem_i_wr_en = 1'b0;
  endtask

  task automatic mem_write_word(input int a, input logic [31:0] d);
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    mem_i_addr = a[9:0];
    mem_i_data = d;
    mem_i_wr_en = 1'b1;
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    mem_i_wr_en = 1'b0;
  endtask

  task automatic mem_read_word(input int a, output logic [31:0] d);
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    mem_i_wr_en = 1'b0;
    mem_i_addr = a[9:0];
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    d = mem_o_data;
  endtask

  task automatic mem_read_all();
    @(negedge mem_clk) cyc_m = cyc_m + 1;
    mem_i_wr_en = 1'b0;
    for (int i = 0; i <= 1024; i++) begin
      if (i > 0) snap[i - 1] = mem_o_data;
      if (i < 1024) mem_i_addr = i[9:0];
      @(negedge mem_clk) cyc_m = cyc_m + 1;
    end
  endtask

  task automatic compare_memory(input string name, input int region, input int use_in);
    int bad;
    logic [31:0] e;
    bad = 0;
    for (int w = 0; w < 1024; w++) begin
      if (w < region) e = use_in ? in_m[w] : exp_m[w];
      else e = sentinel(w);
      checks++;
      if (snap[w] !== e) begin
        errors++;
        bad++;
        if (bad <= 3) $error("[FAIL] %s: mem[%0d]=%08h esperado=%08h", name, w, snap[w], e);
      end
    end
  endtask

  // Passos do modelo de programacao:
  task automatic load_case(input string name);
    $readmemh({"tb/vectors/", name, "_cfg.hex"}, cfg);
    $readmemh({"tb/vectors/", name, "_in.hex"}, in_m);
    $readmemh({"tb/vectors/", name, "_exp.hex"}, exp_m);
  endtask

  logic [1:0] cur_div;

  function automatic logic [31:0] sysctrl(input logic [1:0] div, input logic en, input logic sel);
    return {28'd0, div, en, sel};
  endfunction

  function automatic logic [31:0] aesctrl(input logic [2:0] mode, input logic dec, input logic st);
    return {27'd0, mode, dec, st};
  endfunction

  // Passos 1 a 8:
  task automatic steps_config(input int region, input logic [1:0] div);
    wr(A_SYS_CTRL, sysctrl(div, 1'b0, 1'b0)); // 1: MEM_SEL_AES = 0
    mem_load_input(region); // 2: entrada na memoria
    for (int k = 0; k < 4; k++) wr(A_KEY0 + 6'(k), cfg[k]); // 3: KEY
    for (int k = 0; k < 4; k++) wr(A_IV0  + 6'(k), cfg[4 + k]); // 4: IV
    wr(A_CTR_HI, cfg[8]); // 5: COUNTER
    wr(A_CTR_LO, cfg[9]);
    wr(A_NBLK, cfg[10]); // 6: NUM_BLOCKS
    wr(A_AES_CTRL, aesctrl(cfg[11][2:0], cfg[12][0], 1'b0)); // 7: MODE/DECRYPT, sem START
    wr(A_SYS_CTRL, sysctrl(div, 1'b1, 1'b0)); // 8: PLL_DIV_SEL + PLL_ENABLE
    cur_div = div;
  endtask

  task automatic poll_lock(input string name);
    int n;
    n = 0;
    rv = 32'h0;
    while (rv[0] !== 1'b1 && n < MAX_POLLS) begin
      rd(A_SYS_ST);
      n++;
    end
    check_int({name, ": PLL_LOCKED"}, rv[0], 1);
  endtask

  task automatic poll_done(input string name, output logic [31:0] st);
    int n;
    n = 0;
    rv = 32'h0;
    while (rv[1] !== 1'b1 && n < MAX_POLLS) begin
      rd(A_AES_ST);
      n++;
    end
    st = rv;
    check_int({name, ": DONE alcancado"}, n < MAX_POLLS, 1);
  endtask

  // Fluxo completo dos 14 passos:
  task automatic e2e(input string name, input logic [1:0] div, input int force_mode);
    int region, nb, experr;
    logic [31:0] st;
    load_case(name);
    region = cfg[14];
    nb = cfg[10];
    experr = cfg[13];
    if (force_mode >= 0) begin
      cfg[11] = force_mode;
      experr = 1;
    end
    steps_config(region, div); // 1 a 8
    poll_lock(name); // 9
    wr(A_SYS_CTRL, sysctrl(div, 1'b1, 1'b1)); // 10: MEM_SEL_AES = 1
    wr(A_AES_CTRL, aesctrl(cfg[11][2:0], cfg[12][0], 1'b1)); // 11: START
    poll_done(name, st); // 12
    check_int({name, ": BUSY = 0"}, st[0], 0);
    check_int({name, ": DONE = 1"}, st[1], 1);
    check_int({name, ": ERROR"}, st[2], experr);
    check_int({name, ": BLOCKS_DONE"}, st[11:3], experr ? 0 : nb);
    wr(A_SYS_CTRL, sysctrl(div, 1'b1, 1'b0)); // 13: MEM_SEL_AES = 0
    mem_read_all(); // 14
    compare_memory(name, region, (experr != 0) ? 1 : 0);
    $display("[INFO] %s (div %0d): concluido, erros acumulados = %0d", name, div, errors);
  endtask

  // Cenarios de integracao:
  // 4. PLL desligado com o AES dono da memoria:
  task automatic sc_pll_off_owner(input logic [1:0] div);
    logic [31:0] d;
    load_case("ecb_enc_1blk");
    steps_config(cfg[14], div);
    poll_lock("pll_off");
    wr(A_SYS_CTRL, sysctrl(div, 1'b1, 1'b1)); // AES passa a ser o dono
    wr(A_SYS_CTRL, sysctrl(div, 1'b0, 1'b1)); // PLL desligado com o AES dono
    rd(A_SYS_ST);
    check_int("pll_off: PLL_LOCKED = 0", rv[0], 0);
    wr(A_SYS_CTRL, sysctrl(div, 1'b0, 1'b0)); // devolve a memoria
    mem_write_word(700, 32'hCAFE_0001);
    mem_write_word(701, 32'hCAFE_0002);
    mem_read_word(700, d);
    check32("pll_off: memoria acessivel apos devolver a posse (700)", d, 32'hCAFE_0001);
    mem_read_word(701, d);
    check32("pll_off: memoria acessivel apos devolver a posse (701)", d, 32'hCAFE_0002);
  endtask

  // 5. Novo lock depois de uma operacao:
  task automatic sc_relock_no_start(input logic [1:0] div);
    e2e("ecb_enc_1blk", div, -1); // deixa o toggle de START em 1
    wr(A_SYS_CTRL, sysctrl(div, 1'b0, 1'b0)); // desliga o PLL
    wr(A_SYS_CTRL, sysctrl(div, 1'b1, 1'b0)); // liga de novo
    poll_lock("relock");
    rd(A_AES_ST);
    check_int("relock: BUSY = 0 e DONE = 0 apos novo lock", rv[1:0], 0);
    check_int("relock: BLOCKS_DONE = 0", rv[11:3], 0);
  endtask

  // 6. Reset no meio de uma operacao de 256 blocos:
  task automatic sc_reset_mid_op(input logic [1:0] div);
    logic [31:0] st;
    load_case("ecb_enc_256blk");
    steps_config(cfg[14], div);
    poll_lock("reset_mid");
    wr(A_SYS_CTRL, sysctrl(div, 1'b1, 1'b1));
    wr(A_AES_CTRL, aesctrl(cfg[11][2:0], cfg[12][0], 1'b1));
    rd(A_AES_ST);
    check_int("reset_mid: operacao em curso (BUSY = 1)", rv[0], 1);
    dly(137);
    rst_n = 1'b0;
    dly(300);
    rst_n = 1'b1;
    dly(SCLK_HALF * 4);
    rd(A_AES_ST);
    check32("reset_mid: AES_STATUS = 0", rv, 32'h0);
    rd(A_SYS_ST);
    check32("reset_mid: SYSTEM_STATUS = 0", rv, 32'h0);
    rd(A_SYS_CTRL);
    check32("reset_mid: SYSTEM_CONTROL = 0", rv, 32'h0);
    rd(A_KEY0);
    check32("reset_mid: KEY0 = 0", rv, 32'h0);
    rd(A_VERSION);
    check32("reset_mid: VERSION", rv, 32'h0001_0000);
    e2e("cbc_enc_2blk", div, -1);
  endtask

  // Sequencia principal:
  initial begin
    errors = 0; checks = 0; dly_cnt = 0; cyc_c = 0; cyc_m = 0; mon_sysclk = 0;
    spi_sclk = 1'b0; spi_cs_n = 1'b1; spi_mosi = 1'b0;
    mem_i_data = '0; mem_i_addr = '0; mem_i_wr_en = 1'b0;
    rst_n = 1'b0;
    dly(200);
    rst_n = 1'b1;
    dly(SCLK_HALF * 4);

    // 1. Estado apos o reset:
    rd(A_AES_ST); check32("reset: AES_STATUS", rv, 32'h0);
    rd(A_SYS_ST); check32("reset: SYSTEM_STATUS", rv, 32'h0);
    rd(A_SYS_CTRL);check32("reset: SYSTEM_CONTROL", rv, 32'h0);
    rd(A_VERSION); check32("reset: VERSION", rv, 32'h0001_0000);

    // 2. Fluxo completo:
    e2e("ecb_enc_1blk", 2'd0, -1);
    e2e("cbc_dec_2blk", 2'd1, -1);
    e2e("ctr_enc_256blk", 2'd2, -1);
    e2e("ecb_dec_256blk", 2'd3, -1);
    e2e("cbc_enc_256blk", 2'd1, -1);
    e2e("ctr_dec_2blk", 2'd0, -1);

    // 3. Configuracao invalida e modo nao implementado:
    e2e("err_nblocks0", 2'd1, -1);
    e2e("ecb_enc_2blk", 2'd1, 2);

    // 4., 5. e 6.:
    sc_pll_off_owner(2'd1);
    sc_relock_no_start(2'd2);
    sc_reset_mid_op(2'd3);

    check_int("sys_clk nunca sobe com PLL_LOCKED = 0 (ha mais de meio ciclo)", mon_sysclk, 0);

    $display("--------------------------------------------------");
    if (errors == 0) begin
      $display("PASS: %0d verificacoes, 0 erros", checks);
      $finish;
    end else begin
      $display("FAIL: %0d verificacoes, %0d erro(s)", checks, errors);
      $fatal(1, "minisoc_top_tb falhou");
    end
  end

endmodule
