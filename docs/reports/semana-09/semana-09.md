# [PT-BR] Relatório da semana 09 - trilha de Design RTL

## 1. Objetivo da semana

O objetivo é verificar, com a ferramenta Formality da Synopsys, que a _netlist_ sintetizada na semana 08 é logicamente equivalente ao RTL. O fluxo usa as bibliotecas do PDK e o arquivo de _guidance_ (SVF) gerado pela síntese. O PLL (`minisoc_pll_mock`) e a memória (`minisoc_memory`) são tratados como caixas-pretas (_blackboxes_), do mesmo modo que na síntese. Além disso, as _netlists_ de comparação são as rodadas `run_div8` e `run_div4`. As rodadas `run_div1` e `run_div2` não fecham o _timing_ e não foram verificadas no Formality.

## 2. Arquivos novos ou alterados

| Arquivo | Função |
|---|---|
| `formal/scripts/fm_run.tcl` | _Script_ do Formality para ler o SVF, biblioteca, RTL e _netlist_, faz `match` e `verify` e grava os relatórios. |
| `formal/scripts/make_mutant.sh` | Cria uma cópia do `key_exp` com um erro inserido, para um exercício de diagnóstico. |
| `formal/formal.mk` | Alvos `make fm_run_div8`, `fm_run_div4`, `fm_all` e `fm_diag`. |
| `formal/reports/run_div8/`, `run_div4/` e `run_div8_diag/` | Relatórios do Formality de cada execução (`summary.txt`, `unmatched.rpt`, `unread.rpt`, `failing.rpt`, `black_boxes.rpt` etc.). |
| `formal/logs/run_div8/`, `run_div4/` e `run_div8_diag/` | _Logs_ do Formality (`fm_shell.log`). |
| `syn/scripts/run_syn.tcl` | Alterado para gravar o SVF (`set_svf` antes da leitura do RTL e `set_svf -off` depois de gravar a _netlist_). |
| `syn/results/run_div8/` e `run_div4/` | Passam a ter também o `minisoc_top.svf`. |
| `Makefile` | Adiciona `include formal/formal.mk` no final do arquivo. |
| `.gitignore` | Ignora `FM_WORK/` e `fm_shell_command.log*`. |
| `docs/reports/semana-09/` | Este relatório. |

## 3. Fluxo do Formality

## 4. PLL e memória como caixas-pretas (_blackboxes_)

## 5. Resultados

## 6. Pontos não lidos e avisos

## 7. Exercício de diagnóstico

## 8. Limitações e pontos em aberto
