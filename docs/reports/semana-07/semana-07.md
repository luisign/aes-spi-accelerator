# [PT-BR] Relatório da semana 07 - trilha de Design RTL

## 1. Objetivo da semana

Integrar SPI, PLL, AES e memória no `minisoc_top`, validar o fluxo completo de programação com 14 passos de acordo com o documento de especificação _Block Guide_, analisar as travessias de _clock_ (CDC) e fechar o RTL principal do projeto para dar continuidade dos próximos passos do fluxo. Além disso, escrever um novo _testbench_ (`minisoc_top_tb`) para controlar os pinos do SPI e da memória, para realizar os testes.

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

Foi criado o módulo de topo `minisoc_top` ligando os quatro módulos do sistema. Os pinos desse módulo são os mesmos especificados no documento _Block Guide_, que são:

| Grupo | Pinos |
|---|---|
| **Geral** | `clk` (com frequência de 2 GHz, está sempre ligado), `rst_n` (_reset_, que é ativo em `0`) |
| **SPI** | `spi_sclk`, `spi_cs_n`, `spi_mosi`, `spi_miso` |
| **MEMORY DATA** | `mem_clk`, `mem_i_data[31:0]`, `mem_i_wr_en`, `mem_i_addr[9:0]`, `mem_o_data[31:0]` |

O usuário não deve mexer diretamente no sistema da criptografia AES. O sistema escreve e lê registradores pelo SPI e usa a interface MEMORY DATA para colocar e tirar dados da memória, por meio de 14 passos descritos no _Block Guide_. Durante esses passos, o sistema deve colocar dados na memória, configurar o AES, ligar o _clock_, mandar começar, esperar terminar e buscar o resultado, que é o caminho normal do funcionamento do SoC de criptografia. Veja os 14 passos a seguir:

| Passo | Canal | Acontecimento |
|---|---|---|
| 1 | **SPI** | `MEM_SEL_AES = 0`, a memória fica com o usuário |
| 2 | **MEMORY DATA** | Grava os blocos de entrada na memória |
| 3 | **SPI** | Programa `KEY0` a `KEY3` (a chave de 128 bits) |
| 4 | **SPI** | Programa `IV0` a `IV3` (quando o modo usa IV) |
| 5 | **SPI** | Programa `COUNTER_HI` e `COUNTER_LO` (quando necessário) |
| 6 | **SPI** | Programa `NUM_BLOCKS` (de 1 a 256) |
| 7 | **SPI** | Programa `MODE` e `DECRYPT` em `AES_CONTROL` sem `START` ainda |
| 8 | **SPI** | Escolhe `PLL_DIV_SEL` e escreve `PLL_ENABLE = 1` |
| 9 | **SPI** | Lê `SYSTEM_STATUS` até `PLL_LOCKED = 1` |
| 10 | **SPI** | `MEM_SEL_AES = 1`, a memória passa para o AES |
| 11 | **SPI** | Escreve `START = 1` em `AES_CONTROL` |
| 12 | **SPI** | Lê `AES_STATUS` até `DONE = 1` |
| 13 | **SPI** | `MEM_SEL_AES = 0`, a memória volta para o usuário |
| 14 | **MEMORY DATA** | Lê os blocos resultantes |

## 4. Problemas encontrados na integração dos módulos com o módulo de topo

## 5. Testes feitos com `minisoc_top_tb`

Cada caso do _testbench_ `minisoc_top_tb` roda os 14 passos e termina conferindo a memória inteira (1024 palavras). A região processada deve ser igual ao esperado, e todo o resto deve continuar com o valor chamado "sentinela" que o teste colocou antes (assim pode-se descobrir se o AES escreveu onde não devia). Também confere, no `AES_STATUS`: `BUSY = 0`, `DONE = 1`, `ERROR` certo e `BLOCKS_DONE` igual ao número de blocos.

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
