# [PT-BR] Relatório da semana 07 - trilha de Design RTL

## 1. Objetivo da semana

Integrar SPI, PLL, AES e memória no `minisoc_top`, validar o fluxo completo de programação com 14 passos de acordo com o documento de especificação do _Block Guide_, analisar as travessias de _clock_ (CDC) e fechar o RTL principal do projeto para dar continuidade dos próximos passos do fluxo.

## 2. Arquivos novos ou alterados
 
| Arquivo | Função |
|---|---|
| `rtl/minisoc_top.sv` | Módulo de topo de todo o sistema |
| `rtl/minisoc_mem/minisoc_memory.sv` | Alteração com nova entrada `aes_rst_n` (_reset_ do ramo do AES) |
| `tb/minisoc_top_tb.sv` | _Testbench_ de sistema (somente o **SPI** e **MEMORY DATA**) |
| `tb/minisoc_aes_top_tb.sv` | Alteração para ligar `aes_rst_n` na memória |
| `Makefile` e `scripts/arquivos.f` | Incluem `minisoc_top.sv` e `minisoc_top_tb` |
| `docs/reports/semana-07/` | Relatórios |

## 3. Implementação do módulo de topo `minisoc_top`

## 4. Problemas encontrados na integração dos módulos com o módulo de topo

## 5. Testes feitos com `minisoc_top_tb`

## 6. Execução e resultados

Os resultados para o _lint_ do projeto foram os seguintes, com o comando `make` executando os 6 _testbenches_ do projeto:

| _Testbench_ | _Lint_ | Simulação |
|---|---|---|
| `minisoc_aes_transforms_tb` | 0 | `PASS: 1795` |
| `minisoc_aes_key_exp_tb` | 0 | `PASS: 325` |
| `minisoc_aes_dp_tb` | 0 | `PASS: 563` |
| `minisoc_spi_pll_tb` | 0 | `PASS: 393` |
| `minisoc_aes_top_tb` | 0 | `PASS: 33041` |
| `minisoc_top_tb` | 0 | `PASS: 10319` |

O _log_ completo está em `docs/reports/semana-07/semana-07-make.log`, e do _testbench_ `minisoc_top_tb` em `docs/reports/semana-07/semana-07-make-minisoc_top_tb.log`.

## 7. Observações
