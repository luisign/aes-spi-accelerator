# [PT-BR] Relatório da semana 07 - trilha de Design RTL

## 1. Objetivo da semana

Integrar **SPI**, **PLL**, **AES** e memória no `minisoc_top`, validar o fluxo completo de programação com 14 passos de acordo com o documento de especificação _Block Guide_, analisar as travessias de _clock_ (_Clock Domain Crossing_) e fechar o RTL principal do projeto para dar continuidade dos próximos passos do fluxo. Além disso, escrever um novo _testbench_ (`minisoc_top_tb`) para controlar os pinos do SPI e da memória, para realizar os testes.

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

O usuário não deve mexer diretamente no sistema do **AES**. O sistema escreve e lê registradores pelo **SPI** e usa a interface **MEMORY DATA** para colocar e tirar dados da memória, por meio de 14 passos descritos no _Block Guide_. Durante esses passos, o sistema deve colocar dados na memória, configurar o **AES**, ligar o _clock_, mandar começar, esperar terminar e buscar o resultado, que é o caminho normal do funcionamento do SoC de criptografia. Veja os 14 passos a seguir:

| Passo | Canal | Acontecimento |
|---|---|---|
| 1 | **SPI** | `MEM_SEL_AES = 0`, a memória fica com o usuário |
| 2 | **MEMORY DATA** | Grava os blocos de entrada na memória |
| 3 | **SPI** | Programa `KEY0` a `KEY3` (a chave de 128 bits) |
| 4 | **SPI** | Programa `IV0` a `IV3` (quando o modo usa IV, como o CBC e o CTR) |
| 5 | **SPI** | Programa `COUNTER_HI` e `COUNTER_LO` (quando necessário, no modo CTR) |
| 6 | **SPI** | Programa `NUM_BLOCKS` (de 1 a 256) |
| 7 | **SPI** | Programa `MODE` e `DECRYPT` em `AES_CONTROL` sem `START` ainda |
| 8 | **SPI** | Escolhe `PLL_DIV_SEL` e escreve `PLL_ENABLE = 1` |
| 9 | **SPI** | Lê `SYSTEM_STATUS` até `PLL_LOCKED = 1` |
| 10 | **SPI** | `MEM_SEL_AES = 1`, a memória passa para o AES |
| 11 | **SPI** | Escreve `START = 1` em `AES_CONTROL` |
| 12 | **SPI** | Lê `AES_STATUS` até `DONE = 1` |
| 13 | **SPI** | `MEM_SEL_AES = 0`, a memória volta para o usuário |
| 14 | **MEMORY DATA** | Lê os blocos resultantes |

Um exemplo de caso de uso no modo **CBC** seria:

1. Pelo **SPI**, `MEM_SEL_AES = 0`, a memória é do usuário/programa;
2. Pela **MEMORY DATA**, o usuário/programa grava 8 palavras de 32 bits nos endereços 0 a 7 da memória do MiniSoC;
3. Pelo **SPI**, o usuário/programa escreve a chave de 128 bits;
4. Pelo **SPI**, escreve o vetor de inicialização (IV);
5. Não escreve os programas `COUNTER_HI` e `COUNTER_LO`, já que o modo é o **CBC**;
6. Pelo **SPI**, o usuário/programa escreve `NUM_BLOCKS = 2`, que é a quantidade de blocos que a AES deve processar;
7. Pelo **SPI**, o usuário/programa escreve `MODE = CBC`, `DECRYPT = 0` e `START = 0`;
8. Pelo **SPI**, o usuário/programa liga o **PLL** (`PLL_ENABLE = 1`, com um divisor);
9. O usuário/programa espera `PLL_LOCKED = 1`;
10. Pelo **SPI**, `MEM_SEL_AES = 1`, a memória passa para o controle do AES;
11. Pelo **SPI**, o usuário/programa escreve `START = 1` e o AES cifra os 2 blocos e grava o resultado nos endereços 0 a 7;
12. Pelo **SPI**, o usuário/programa lê `AES_STATUS` até `DONE = 1`. `ERROR` deve estar em `0`;
13. Pelo **SPI**, `MEM_SEL_AES = 0`, a memória volta para o controle do usuário/programa;
14. Pela **MEMORY DATA**, o usuário/programa lê os endereços 0 a 7, onde está o texto cifrado.

## 4. Problemas encontrados na integração dos módulos com o módulo de topo

| Problema | Correção |
|---|---|
| Com o **PLL** desligado e o **AES** dono da memória, o `sys_clk` parava e o ramo do **AES** do MUX de _clock_ não conseguia desligar, e a memória ficava presa ao **AES** | A memória ganhou o sinal `aes_rst_n` ligado ao _reset_ do domínio do sistema. Ao perder o _lock_, a posse volta à interface externa |
| Um `START` antigo (_toggle_ em `1`) reapareceria como `START` espúrio depois de um novo _lock_. Um `START` espúrio é um `START` que o AES enxerga sem que o usuário/programa tenha escrito `START = 1`. | O _toggle_ de `START` é zerado enquanto `PLL_LOCKED = 0` |

### 4.1. Limitações e decisões gerais do sistema

| Item | Comportamento |
|---|---|
| `MODE 2`, `3` e `4` (**PCBC**, **CFB** e **OFB**, respectivamente) | Geram `ERROR`. A implementação desses modos é prevista para a semana 10 do fluxo do projeto |
| **CTR** | Contador de 64 bits, módulo 2^64. O estouro além dessa quantidade de bits não foi definido |
| `VERSION`, um registrador de leitura que guarda a versão do front-end do chip, que no _Block Guide_ pede para ter | Escolhi identificar como `0x0001_0000` |
| Quadro com `RSV = 1` | Ignorado (escrita ou leitura). Fazer isso evita que um comando mal formado mude um registrador por engano |
| _Frame_ com menos de 40 bits | É descartado. O chip só deve saber que um comando está completo quando recebe os 40 bits |
| `START` com **PLL** travado = `0` ou com `BUSY = 1` | É ignorado |
| Desligar o **PLL** durante `BUSY` | Aborta a operação, e a memória fica parcial e a posse volta à interface externa |
| Endereço não mapeado | Leitura devolve `0` e escrita é ignorada |
| Modelo do **PLL** | Modelo RTL _mockado_ para integração (LIM-PLL-01), _lock_ pseudoaleatório de 16 a 47 ciclos de `clk` |

## 5. Testes feitos com `minisoc_top_tb`

Cada caso do _testbench_ `minisoc_top_tb` roda os 14 passos e termina conferindo a memória inteira (1024 palavras). A região processada deve ser igual ao esperado, e todo o resto deve continuar com o valor chamado "sentinela" que o teste colocou antes. O valor "sentinela" é um valor conhecido que o teste grava em todas as posições da memória que não fazem parte dos dados. Depois de uma operação, o _testbench_ lê a memória toda. A região processada deve ter o resultado esperado. Todo o resto deve continuar com o valor "sentinela" (assim pode-se descobrir se o **AES** escreveu onde não devia). Também confere, no `AES_STATUS`: `BUSY = 0`, `DONE = 1`, `ERROR` certo e `BLOCKS_DONE` igual ao número de blocos.

O _testbench_ utiliza os pinos do módulo `minisoc_top` gerando o protocolo **SPI** (Mode 0, 40 bits por comando, leitura em 2 comandos) e escreve/lê a memória pela interface **MEMORY DATA**. Ele não instancia diretamente os sinais internos, exceto em um monitor do `sys_clk`, que olha dois sinais internos (`dut.sys_clk` e `dut.pll_locked`), implementado dentro do _testbench_. Também gera três sinais de _clock_, que são: `clk` com período de 10, `mem_clk` com período de 100 e `spi_sclk` com período de 800 (a unidade é 50 ps, ou seja, 2 GHz, 200 MHz e 25 MHz). O script Python `scripts/gen_vectors.py` calcula o AES por conta própria, e foi conferido contra os vetores oficiais da FIPS-197 e da NIST. O _testbench_ lê os arquivos de `tb/vectors/`. Também possui um _watchdog_ contra travamento e termina com `$fatal` se algo falhar. Também imprime `PASS` ou `FAIL` e o número de verificações.

Cada caso é definido por um conjunto de três arquivos de vetores em `tb/vectors/` (configuração, entrada e saída esperada), indicando seu modo, sentido, número de blocos, chave e IV. O divisor do **PLL** de cada caso é escolhido no próprio _testbench_. A seguir, a tabela para cada caso:

| Número | Caso | Modo e sentido | Blocos | Divisor do PLL |
|---|---|---|---|---|
| 1 | `ecb_enc_1blk` | ECB, cifra | 1 | /1 (2 GHz) |
| 2 | `cbc_dec_2blk` | CBC, decifra | 2 | /2 |
| 3 | `ctr_enc_256blk` | CTR, cifra | 256 | /4 |
| 4 | `ecb_dec_256blk` | ECB, decifra | 256 | /8 |
| 5 | `cbc_enc_256blk` | CBC, cifra | 256 | /2 |
| 6 | `ctr_dec_2blk` | CTR, decifra | 2 | /1 |
| 7 | `err_nblocks0` | NUM_BLOCKS = 0 (inválido) | 0 | /2 |
| 8 | `ecb_enc_2blk` com MODE = 2 | PCBC (não implementado) | 2 | /2 |

Cada caso executa os 14 passos necessários vistos neste _report_. Os casos rodam um depois do outro, sem _reset_ entre eles, e isso também verifica que o sistema continua funcionando depois de várias operações. Os 4 divisores são usados para que o `sys_clk` tenha frequências diferentes em relação ao **SPI** e à memória. Nos casos 7 e 8 a resposta certa é `ERROR = 1`, `DONE = 1`, `BLOCKS_DONE = 0` e a memória sem alterações.

Além dos 8 casos, há mais 2 execuções completas dos 14 passos que ficam dentro de dois cenários:

| Casos extras | Dentro de qual cenário | Para que serve |
|---|---|---|
| `ecb_enc_1blk` (de novo, mas com divisor /4) | Novo _lock_ do **PLL** | Faz uma operação completa antes, para deixar o `START` na posição ligada, então o teste desliga e religa o **PLL** e vê se aparece um `START` falso |
| `cbc_enc_2blk` (com divisor /8) | _Reset_ no meio da operação | Depois do _reset_, deve ser provado que o chip volta a funcionar normalmente |

### 5.1. Cenários de integração
 
Além dos casos vistos, o _testbench_ executa quatro cenários que só fazem sentido com o sistema completo com o RTL do **SPI**, **AES**, **PLL** e memória, e que verificam o comportamento do chip em situações fora do caminho normal:
 
| Cenário | O que o teste faz | O que deve acontecer |
|---|---|---|
| Estado depois do _reset_ | Lê `AES_STATUS`, `SYSTEM_STATUS`, `SYSTEM_CONTROL` e `VERSION` depois do _reset_ | Tudo em `0`, e `VERSION = 0x00010000` |
| **PLL** desligado com o **AES** como dono da memória | Segue os passos até entregar a memória ao **AES**, desliga o **PLL**, lê o status, devolve a memória (`MEM_SEL_AES = 0`), escreve 2 palavras e lê de volta | `PLL_LOCKED = 0`, e as 2 palavras são lidas corretamente, o que prova que a posse voltou ao usuário. Não há `START` nesse cenário |
| Novo _lock_ do **PLL** | Faz uma operação completa, desliga e religa o **PLL**, espera o _lock_ e lê `AES_STATUS` | `BUSY = 0`, `DONE = 0` e `BLOCKS_DONE = 0`, ou seja, nenhum `START` espúrio |
| _Reset_ no meio da operação | Inicia 256 blocos, confirma `BUSY = 1`, aperta o _reset_ em um instante qualquer e solta | `AES_STATUS`, `SYSTEM_STATUS`, `SYSTEM_CONTROL` e `KEY0` voltam a `0`, `VERSION` continua certa e uma nova operação completa funciona |

### 5.2. O monitor de `sys_clk`

Além de todos esses casos/testes, também há um monitor que monitora o sinal de _clock_ `sys_clk`. Ele confere se o `sys_clk` bate com o **PLL** destravado, instanciando os sinais internos do `minisoc_top`.

### 5.3 Injeção de defeitos
 
Para saber se o _testbench_ detecta erros, foram colocados 8 defeitos no `minisoc_top` e na memória, um de cada vez, e o _testbench_ rodou de novo. O teste feito deve falhar em cada um:
 
| Defeito injetado | Detectado? |
|---|---|
| Memória sem o _reset_ `aes_rst_n` (posse presa ao **AES**) | Sim |
| Ramo do **AES** da memória usando o _reset_ do usuário | Sim |
| _Toggle_ de `START` não zerado sem _lock_ | Sim |
| _Reset_ do `sys_clk` sem considerar o _lock_ do **PLL** | Sim |
| `START` nunca enviado ao **AES** | Sim |
| `BLOCKS_DONE` lido sem converter de Gray para binário | Sim |
| `DONE` lido sem passar pelos 2 _flip-flops_ de sincronização | Não |
| `START` com um pulso a mais (2 ciclos em vez de 1 ciclo) | Não |

Foram detectados 6 dos 8 defeitos. Os 2 defeitos que passaram são problemas de sincronização, que só aparecem com atrasos ou com uma ferramenta de CDC, pois a simulação do RTL não tem atrasos de fios. O segundo é inofensivo já que o **AES** ignora `START` quando está ocupado.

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
