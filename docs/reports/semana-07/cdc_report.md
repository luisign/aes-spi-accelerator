# [PT-BR] Relatório de CDC da semana 07 - trilha de Design RTL
 
Relatório de técnicas de _Clock Domain Crossing_. Todos os sinais de _clock_ do sistema do MiniSoC AES são tratados como assíncronos entre si: `clk` (2 GHz), `sys_clk` (PLL, 250 MHz a 2 GHz), `spi_sclk` (até 25 MHz) e `mem_clk` (até 200 MHz). Nenhuma ferramenta de CDC foi utilizada ainda.
