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
| `syn/reports/run_div1/`, `run_div2/`, `run_div4/` e `run_div8/` | Relatórios de cada rodada (`qor`, `area`, `power`, `timing_*`, `violators`, `summary.txt`). |
| `syn/logs/run_div1/`, `run_div2/`, `run_div4/` e `run_div8/` | _Logs_ do Design Compiler (`dc_shell.log`) de cada rodada. |
| `Makefile` | Adiciona `include syn/syn.mk` no final do arquivo. |
| `docs/reports/semana-08/` | Este relatório. |

Os _netlists_ das outras três rodadas (`run_div1`, `run_div2` e `run_div4`) e os respectivos relatórios (`qor`, `area`, `power`, `timing_*`, `violators`) são gerados pelo `make syn_all` em `syn/results/`, `syn/reports/` e `syn/logs/`, e não foram versionados neste repositório.

## 3. Decisões de síntese

Foram feitas quatro rodadas iguais em tudo no RTL, exceto no período do `sys_clk`, com os divisores definidos no _Block Guide_:
 
| Rodada | Divisor do **PLL** | `sys_clk` | Período |
|---|---|---|---|
| `run_div1` | /1 | 2 GHz | 0,5 nanossegundos |
| `run_div2` | /2 | 1 GHz | 1,0 nanossegundos |
| `run_div4` | /4 | 500 MHz | 2,0 nanossegundos |
| `run_div8` | /8 | 250 MHz | 4,0 nanossegundos |

Os outros _clocks_ são o `clk` 2 GHz (0,5 ns), `spi_sclk` 25 MHz (40 ns) e `mem_clk` 200 MHz (5 ns). O `sys_clk` nasce dentro do **PLL**, então é declarado como _clock_ primário no pino `u_pll/sys_clk_o`. Os quatro _clocks_ são declarados assíncronos entre si (em `set_clock_groups`). Por isso, as travessias de domínio (CDC) não entram na análise de _timing_, então a síntese não confere os caminhos que passam de um para outro. Além disso, `rst_n` é um `false_path`, ou seja, seu _timing_ não vai ser conferido na síntese também. Se fosse conferido, a ferramenta encontraria violações que não fazem sentido e gastaria área e esforço tentando corrigi-las.

O documento de especificação _Block Guide_ não define atrasos dos pinos I/O, então usei algumas premissas, escritas no começo do arquivo de SDC, explicadas na tabela a seguir. Sem essas premissas, a síntese pode ignorar os caminhos que chegam ou saem dos pinos, ou considerar que o sinal chega ou sai no instante exato do _clock_, o que não acontece na vida real.

| Premissa | Para que serve |
|---|---|
| Atraso de entrada e saída nos pinos (**SPI** e **MEMORY DATA**) de 30% do período | Diz quanto do ciclo o mundo externo já gastou antes do sinal chegar ao pino, ou vai gastar depois que ele sai. O circuito fica com os 70% restantes. |
| _Blackboxes_ da memória e do **PLL** com tempo de saída depois do _clock_ (**Tco**) de 30% do período | O **Tco** (_clock-to-output_, ou "do _clock_ até a saída") é o tempo que a saída de um bloco leva para mudar depois que a borda do _clock_ chega. A memória e o **PLL** são caixas-pretas/_blackboxes_, sem lógica por dentro. Sem esses números, a ferramenta de síntese não sabe quanto tempo o dado leva para sair da memória, nem quanto antes do _clock_ ele precisa chegar. Por isso, foi inferido que esse tempo é de 30% do período. |
| _Blackboxes_ com tempo de preparo na entrada (**Tsu**) de 10% do período | O **Tsu** (_setup time_, ou "tempo de preparação") é o tempo que o dado precisa ficar estável antes da borda do _clock_, para o bloco conseguir capturá-lo. Como a memória é uma _blackbox_, a ferramenta de síntese não sabe esse valor, então foi inferido que é de 10% do período. |
| Incerteza de _clock_ de 0,05 nanossegundos (_setup_) e 0,02 nanossegundos (_hold_) | O sinal de _clock_ na vida real não chega exatamente no instante ideal, ele pode adiantar ou atrasar (chama-se _jitter_/variação). A incerteza é uma margem de segurança. A ferramenta de síntese trata o _clock_ como se ele pudesse chegar um pouco pior do que o ideal, e aprova o circuito se ele funcionar assim. O valor é maior no _setup_ (0,05 nanossegundos) do que no _hold_ (0,02 nanossegundos). |
| _Hold_ do dispositivo externo na memória de -0,05 nanossegundos | O _hold time_ é o tempo que o dado precisa continuar estável depois da borda do _clock_. Esta premissa diz qual é esse requisito para o dispositivo externo ligado à memória. O valor é negativo (-0,05 nanossegundos), e no SDC o sinal é invertido (vira +0,05 no `set_output_delay -min`). Sem essa premissa, o _hold_ nas saídas da memória não seria verificado. |
| Célula `NBUFFX2_RVT` | Todo sinal de entrada vem de uma célula que o dirige, e leva algum tempo para fazer um sinal subir/descer. Essa premissa diz que cada pino de entrada é dirigido por um _buffer_ `NBUFFX2_RVT`, da biblioteca. Sem ela, a ferramenta assume algum _driver_ ideal que muda o sinal instantaneamente. |
| Carga de 10 femtofarads em `spi_miso` | Todo pino de saída liga em algo fora do chip, e isso cria uma capacitância que a saída precisa carregar. Quanto maior a carga, mais lenta é a saída. Essa premissa diz que o `spi_miso` tem 10 femtofarads. Nas saídas `mem_o_data` a carga não é repetida, porque ela está dentro do **Tco** da memória. Caso repetisse, a ferramenta somaria cerca de 2 nanossegundos de atraso e mostraria uma violação falsa nos _reports_ da síntese. |

Outros detalhes do _flow_ para a síntese foram:
- `compile_ultra -no_autoungroup` (mantém a hierarquia);
- `set_dont_touch` nas instâncias `u_pll` e `u_mem`;
- `set_fix_multiple_port_nets -all -buffer_constants` (para o _netlist_ sair sem `assign`);
- `set_ungroup` em `shift_rows` e `inv_shift_rows` (esses dois módulos só têm fios, e sem dissolvê-los, a síntese iria pôr _buffers_ no caminho crítico do AES).

## 4. Resultados

| Item | div1 (2 GHz) | div2 (1 GHz) | div4 (500 MHz) | div8 (250 MHz) |
|---|:---:|:---:|:---:|:---:|
| Erros na síntese | 0 | 0 | 0 | 0 |
| _Latches_ na lógica sintetizada | 0 | 0 | 0 | 0 |
| _Flip-flops_ | 2721 | 2721 | 2721 | 2721 |
| `assign` no _netlist_ | 0 | 0 | 0 | 0 |
| Folga do `sys_clk` | -3,07 nanossegundos | -2,61 nanossegundos | -1,50 nanossegundos | **0,00 nanossegundos** |
| Caminhos violados no `sys_clk` | 2229 | 2220 | 1675 | 0 |
| TNS do `sys_clk` | -3707 | -2547 | -632 | 0 |
| Caminho crítico do `sys_clk` | 3,49 nanossegundos | 3,53 nanossegundos | 3,43 nanossegundos | 3,92 nanossegundos |
| Folga do `clk` (394 caminhos violados) | -1,09 nanossegundos | -0,86 nanossegundos | -1,18 nanossegundos | -1,13 nanossegundos |
| Folga do `mem_clk` | +1,95 nanossegundos | +1,95 nanossegundos | +1,95 nanossegundos | +1,95 nanossegundos |
| Folga do `spi_sclk` | +5,54 nanossegundos | +5,54 nanossegundos | +5,54 nanossegundos | +5,54 nanossegundos |
| Violações de _hold_ | 0 | 0 | 0 | 0 |
| Área das células | 95.613 micrômetros quadrados | 98.120 micrômetros quadrados | 72.694 micrômetros quadrados | 70.682 micrômetros quadrados |
| Área total (com fios estimados) | 120.654 micrômetros quadrados | 123.959 micrômetros quadrados | 97.861 micrômetros quadrados | 97.212 micrômetros quadrados |
| Potência total (_vetorless_) | 2,25 watts | 1,13 watts | 571 miliwatts | 291 miliwatts |
| Potência sem o **PLL** | ≈ 43 miliwatts | ≈ 29 miliwatts | ≈ 19 miliwatts | ≈ 15 miliwatts |

Os resultados da síntese indicam o seguinte:
 
- Somente o divisor /8 (250 MHz) fecha o `sys_clk`. O /4 é o mais próximo, com -1,50 nanossegundos. Nos três divisores que não fecham, o Design Compiler chega a caminhos de 3,43 a 3,53 nanossegundos, mesmo com pressão, então o limite de uma rodada do AES nesta versão é de aproxidamente 3,5 nanossegundos (ou 285 MHz);
- Mais área não comprou velocidade, já que o divisor /4 teve o caminho mais curto (3,43 nanossegundos) com mais 2,8% de área em relação ao divisor /8. O /1 e o /2 gastaram mais de 35% e mais de 39% de área e ficaram com caminhos um pouco mais longos (3,49 nanossegundos e 3,53 nanossegundos).
- `clk` a 2 GHz falha nas quatro rodadas, sempre com os mesmos 394 caminhos violados. A folga muda de uma rodada para outra (de -0,86 a -1,18 nanossegundos) porque a otimização da ferramenta Design Compiler não é idêntica, mas o problema vem do RTL, não do `sys_clk`.
- Como critério de aceite para esta semana, a síntese roda sem erro, não há _latch_ não intencional, e o _timing_ fecha a 250 MHz. O que não fecha (`clk` a 2 GHz e `sys_clk` em /1, /2 e /4) tem plano de correção na seção 8 deste documento.

## 5. Área

Área das células por módulo na unidade de micrômetros quadrados:
 
| Módulo | div1 | div2 | div4 | div8 |
|---|---|---|---|---|
| `minisoc_top` (total) | 95.613 | 98.120 | 72.694 | 70.682 |
| `u_aes` (AES completo) | 88.079 | 90.657 | 65.163 | 63.115 |
| `u_aes/u_core` (_datapath_) | 73.378 | 78.346 | 53.836 | 52.577 |
| `u_key_exp` (expansão da chave) | 28.235 | 33.131 | 22.527 | 22.362 |
| `u_sub_bytes` (16 S-boxes) | 18.223 | 18.277 | 11.904 | 11.703 |
| `u_inv_sub_bytes` (16 S-boxes inversas) | 16.857 | 16.839 | 11.671 | 11.634 |
| `u_inv_mix_columns` | 3.238 | 3.287 | 2.520 | 2.176 |
| `u_mix_columns` | 1.844 | 1.852 | 1.551 | 1.244 |
| `u_spi` | 7.072 | 7.004 | 7.065 | 7.099 |

## 6. Caminhos críticos

### 6.1. `clk` (2 GHz):
 
A 2 GHz, o período do `clk` é 0,5 nanossegundos. Descontando a incerteza do _clock_ (0,05 nanossegundos) e o _setup_ do flip-flop (0,03 nanossegundos), sobram 0,42 nanossegundos de tempo disponível para a lógica entre dois flip-flops, o que dá espaço para só 2 ou 3 portas lógicas, já que uma porta lógica leva algo perto de 0,15 a 0,2 nanossegundos. O caminho crítico (valores da rodada **div8**) tem 6 níveis de lógica (aproximadamente de 1,55 nanossegundos), de acordo com a tabela a seguir:

| Caminho | Folga aproximada | O que acontece |
|---|---|---|
| `gray_s2_q` -> `rd_hold_q` | **-1,13 nanossegundos** | A conversão de Gray para binário do `BLOCKS_DONE` (4 XOR em série) e depois o MUX de leitura do SPI, e isso ocorre em somente um ciclo de `clk` |
| _frame_ SPI -> `key_q`, `iv_q`, `counter`, `num_blocks` | -0,1 nanossegundos a -0,2 nanossegundos | Decodifica o endereço do _frame_ e habilita a escrita em 128 _flip-flops_ de uma vez |
| _frame_ SPI -> `mode`, `decrypt`, `start_tog` | -0,1 nanossegundos a -0,2 nanossegundos | Mesma ideia da linha anterior, só que com menos carga |

### 6.2. `sys_clk`:

Em cada ciclo, o dado sai do registrador `state_q`, passa por S-box/**SubBytes**, **ShiftRows**, **MixColumns**, MUX, **AddRoundKey**, **InvMixColumns** e outro MUX, e volta para o `state_q`. A tabela abaixo mostra um exemplo da rodada de 250 MHz, medido antes da dissolução do `shift_rows` que adicionava _buffers_ desnecessários:

| Etapa | Atraso em nanossegundos |
|:---:|:---:|
| `state_q` | 0,12 |
| S-box (**SubBytes**) | 1,20 |
| **ShiftRows** | 0,38 |
| **MixColumns** | 0,57 |
| MUX de entrada do **AddRoundKey** | 0,18 |
| **AddRoundKey** | 0,27 |
| **InvMixColumns** | 0,91 |
| MUX de saída até `state_q` | 0,40 |
| **Total** | **4,03** (folga de -0,11 nessa rodada) |

## 7. Potência estimada

| | div1 | div2 | div4 | div8 |
|---|---|---|---|---|
| Total | 2,25 watts | 1,13 watts | 571 miliwatts | 291 miliwatts |
| _blackbox_ **PLL** | 2,21 watts (98,1%) | 1,10 watts (97,4%) | 551 miliwatts (96,6%) | 276 miliwatts (94,6%) |
| `u_aes` | 37,1 miliwatts | 22,8 miliwatts | 13,1 miliwatts | 9,1 miliwatts |
| `u_spi` | 6,1 miliwatts | 6,1 miliwatts | 6,1 miliwatts | 6,1 miliwatts |
| Vazamento (_leakage_) total | 8,7 miliwatts | 9,2 miliwatts | 6,7 miliwatts | 6,3 miliwatts |

## 8. Construções ineficientes e plano de correção

A tabela a seguir mostra construções ineficientes no quesito de área, _timing_, etc. no RTL que podem ser corrigidas.

| Problema | Onde | Custo | Correção proposta |
|---|---|---|---|
| Conversão de código Gray para binário feita em `clk` e ligada direto ao MUX de leitura do **SPI** | `minisoc_top.sv` (`gray2bin`) -> `minisoc_spi.sv` (`rd_hold_q`) | Pior caminho do `clk` (com −1,13 nanossegundos na síntese do div8) | Registrar a saída do `gray2bin`. A leitura do `BLOCKS_DONE` ganha um ciclo de `clk`, o que não importa, pois um _frame_ SPI leva igual ou mais do que 1,6 microssegundo de _timing_ |
| Decodificação de escrita dos registradores alimenta 128 _flip-flops_ de uma vez | `minisoc_spi.sv` | Os demais caminhos do `clk` (entre os 394 vistos) | Registrar o endereço decodificado (com um ciclo de _clock_ a mais) ou declarar _multicycle_ no SDC, justificado porque o barramento do _frame_ fica estável por igual ou mais que 1,6 microssegundo (40 bits × 40 nanossegundos) |
| 11 chaves de rodada guardadas | `minisoc_aes_key_exp.sv` (`rk_q`, dá 1408 _flip-flops_) | 52% dos _flip-flops_, pois `u_key_exp` é 32% da área | Expandir a chave durante a rodada (guardar só a chave atual). Isso economiza aproximadamente 1280 _flip-flops_ (e uma estimativa de 8,5 mil micrômetros quadrados de área), mas a decifragem pede a ordem inversa, então precisa de mais controle/análise mais aprofundada sobre isso |
| A mesma chave existe 3 vezes (`key_q` no **SPI**, `key_q` no `aes_top` e `rk[0]`) | módulo **SPI**, `aes_top` e `key_exp` | De área, aproximadamente 0,9 mil micrômetros quadrados por cópia de 128 bits (média de 6,9 micrômetros quadrados por _flip-flop_) | As cópias entre os domínios `clk` e `sys_clk` são intencionais (é estratégia de CDC), e a de `rk[0]` é redundante |
| Cifragem e decifragem sempre presentes, em série | `minisoc_aes_dp.sv` | Caminho de 3,9 nanossegundos que provavelmente é falso, e decifra aproximadamente 19% da área | Declarar o caminho como falso no SDC, e se o AES precisar de mais velocidade, dividir a rodada em 2 estágios (perto de 2 nanossegundos, mas o custo poderia ser de 2 ciclos por rodada e mais 128 _flip-flops_ adicionais) |
| `shift_rows` e `inv_shift_rows` só têm fios | `minisoc_aes_*_shift_rows.sv` | Buffers de passagem de aproximadamente 0,4 nanossegundos | Já resolvido no _flow_ da síntese com `set_ungroup` |
| Saídas sem uso (por exemplo `busy_o`) | `minisoc_aes_top.sv` | Gera avisos no `check_design` e sem custo de área relevante | Remover da interface ou deixar documentado |

A frequência do `sys_clk` é um dos pontos que sugerem mais atenção com o RTL, pois somente o divisor /8 (250 MHz) fecha o _timing_, e as medições mostram que o AES precisa de mais ou menos 3,5 nanossegundos por rodada. O /4 (500 MHz, 2 nanossegundos) exigiria cortar uma rodada de criptografia em 2 estágios. O /2 e o /1 exigiriam algo como 4 a 8 estágios por rodada, o que fica fora do escopo da versão do RTL atual, a não ser que seja necessário fechar o _timing_ nessas frequências.

## 9. Limitações e pontos em aberto

- A estratégia de CDC fica fora da análise de _timing_ por causa dos grupos assíncronos, então a proteção é estrutural, do RTL feito na semana 07. É necessário conferir isso;
- É necessária confirmação se as frequências do _Block Guide_ (`clk` a 2 GHz e os divisores do `sys_clk`) são metas obrigatórias desta etapa, e se as premissas de I/O apresentadas neste documento (30%, 10%) são aceitáveis para o projeto;
- Nas violações no `clk` (2 GHz), são 394 caminhos violados, com folga entre -0,86 ns e -1,18 ns, os mesmos em todas as rodadas (não dependem do divisor do PLL). A causa é a cadeia de XOR da conversão Gray para binário (`gray2bin`) somada ao multiplexador de leitura do SPI, que não cabe no período de 0,5 ns. Plano de correção: registrar a saída do `gray2bin` e a decodificação de escrita, para dividir a lógica em mais de um ciclo;
- Na _log_ da síntese, o aviso de `max_capacitance` na rede `u_key_exp/n59`, a capacitância é 8,56 femtofarads contra o limite de 8,00 femtofarad. Aparece nas rodadas div2, div4 e div8, e não na div1. Não afeta o resultado funcional e deve ser tratado nas próximas etapas;
- Na síntese ainda não existe _layout_, o que é tarefa de outras trilhas desse programa, então o Design Compiler estima o atraso dos fios com uma tabela da biblioteca. Em alguns módulos isso soma cerca de 0,3 a 0,5 nanossegundos já no primeiro pino. Depois do _place and route_, os atrasos reais devem ser menores.
