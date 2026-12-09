# [PT-BR] Relatório da semana 08 - trilha de Design RTL

## 1. Objetivo da semana
 
O objetivo principal é fazer a primeira síntese lógica do projeto, no módulo de topo, `minisoc_top`, com a ferramenta _Design Compiler_, depois escrever as restrições de _timing_ (SDC) do sistema e analisar área, _timing_ e potência estimada, indicando os caminhos críticos e as construções do RTL. O PLL (`minisoc_pll_mock`) e a memória (`minisoc_memory`) são tratados como caixas-pretas. A síntese foi repetida para os 4 divisores do PLL (/1, /2, /4 e /8), para ver até que frequência de `sys_clk` o RTL atual chega.

## 2. Arquivos novos ou alterados

| Arquivo | Função |
|---|---|
| `syn/scripts/run_syn.tcl` | _Script_ Tcl de síntese lógica (leitura, restrições, `compile_ultra`, saídas e relatórios/_reports_). |
| `syn/scripts/syn_files.tcl` | Lista dos arquivos RTL que devem ser lidos na síntese. |
| `syn/sdc/minisoc_top.sdc` | Restrições de _timing_ (_clocks_, grupos assíncronos, I/O, caixas-pretas/_blackboxes_). |
| `syn/rtl_bb/minisoc_pll_mock_bb.sv` e `minisoc_memory_bb.sv` | _Blackboxes_ com as portas do **PLL** e da memória. |
| `syn/syn.mk` | Alvos `make syn_run_div1`, `syn_run_div2`, `syn_run_div4`, `syn_run_div8` e `syn_all`. |
| `syn/results/run_div8/` | _Netlist_ (`minisoc_top_netlist.v`) e SDC final da rodada que fecha o _timing_. |
| `Makefile` | Adiciona `include syn/syn.mk` no final do arquivo. |
| `docs/reports/semana-08/` | Este relatório. |

Os _netlists_ das outras três rodadas (`run_div1`, `run_div2` e `run_div4`) e os respectivos relatórios (`qor`, `area`, `power`, `timing_*`, `violators`) são gerados pelo `make syn_all` em `syn/results/`, `syn/reports/` e `syn/logs/`, e não foram versionados neste repositório.

## 3. Relatório de síntese

Foram feitas quatro rodadas iguais em tudo no RTL, exceto no período do `sys_clk`, com os divisores definidos no Block Guide:
 
| Rodada | Divisor do **PLL** | `sys_clk` | Período |
|---|---|---|---|
| `run_div1` | /1 | 2 GHz | 0,5 ns |
| `run_div2` | /2 | 1 GHz | 1,0 ns |
| `run_div4` | /4 | 500 MHz | 2,0 ns |
| `run_div8` | /8 | 250 MHz | 4,0 ns |

Os outros _clocks_ são o `clk` 2 GHz (0,5 ns), `spi_sclk` 25 MHz (40 ns) e `mem_clk` 200 MHz (5 ns). O `sys_clk` nasce dentro do **PLL**, então é declarado como _clock_ primário no pino `u_pll/sys_clk_o`. Os quatro _clocks_ são declarados assíncronos entre si (em `set_clock_groups`). Por isso, as travessias de domínio (CDC) não entram na análise de _timing_, então a síntese não confere os caminhos que passam de um para outro. Além disso, `rst_n` é um `false_path`, ou seja, seu _timing_ não vai ser conferido na síntese também. Se fosse conferido, a ferramenta encontraria violações que não fazem sentido e gastaria área e esforço tentando corrigi-las.

## 4. Resultados

## 5. Área

## 6. Caminhos críticos

### 6.1. `clk` (2 GHz):

### 6.2. `sys_clk`:

## 7. Potência estimada

## 8. Construções ineficientes e plano de correção

## 9. Limitações e pontos em aberto

## 10. Conclusão
