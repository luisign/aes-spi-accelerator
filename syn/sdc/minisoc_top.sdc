if {![info exists SYS_PERIOD]} { set SYS_PERIOD 4.0 }

# PERIODOS:
set CLK_PERIOD 0.5; # clk de 2 GHz (REQ-CLK-01)
set SPI_PERIOD 40.0; # spi_sclk de 25 MHz (REQ-SPI-01)
set MEM_PERIOD 5.0; # mem_clk de 200 MHz

# PREMISSAS (explicadas no relatorio da semana):
set IO_FRAC 0.30; # atraso de entrada/saida nos pinos = 30% do periodo do clock
set TCO_FRAC 0.30; # blackbox: clock -> saida = 30% do periodo
set TSU_FRAC 0.10; # blackbox: setup na entrada = 10% do periodo
set UNC_SETUP 0.05; # incerteza de clock (setup) em nanossegundos
set UNC_HOLD 0.02; # incerteza de clock (hold) em nanossegundos
set TH_EXT -0.05; # hold do dispositivo externo nos caminhos mem_clk

# Hold externo -0.05 => set_output_delay -min = +0.05 (o sinal e invertido):
set OUT_MIN_MEM [expr {-1.0*$TH_EXT}]

set LOAD_FF 10.0; # carga nas saidas, em fF (unidade da biblioteca SAED32 = fF)

# CLOCKS:
create_clock -name clk -period $CLK_PERIOD [get_ports clk]
create_clock -name spi_sclk -period $SPI_PERIOD [get_ports spi_sclk]
create_clock -name mem_clk -period $MEM_PERIOD [get_ports mem_clk]

create_clock -name sys_clk -period $SYS_PERIOD [get_pins u_pll/sys_clk_o]

set_clock_uncertainty -setup $UNC_SETUP [get_clocks *]
set_clock_uncertainty -hold  $UNC_HOLD  [get_clocks *]

# Os 4 grupos de clocks assincronos, que cobre as travessias de dominio (CDC):
set_clock_groups -asynchronous \
  -group [get_clocks clk] \
  -group [get_clocks sys_clk] \
  -group [get_clocks spi_sclk] \
  -group [get_clocks mem_clk]

# RESET (rst_n:):
set_false_path -from [get_ports rst_n]

# SPI:
set_input_delay -clock spi_sclk -max [expr {$IO_FRAC*$SPI_PERIOD}] [get_ports {spi_cs_n spi_mosi}]
set_input_delay -clock spi_sclk -min 0.0 [get_ports {spi_cs_n spi_mosi}]
set_output_delay -clock spi_sclk -max [expr {$IO_FRAC*$SPI_PERIOD}] [get_ports spi_miso]
set_output_delay -clock spi_sclk -min 0.0 [get_ports spi_miso]

# MEMORY DATA:
set_input_delay -clock mem_clk -max [expr {$IO_FRAC*$MEM_PERIOD}] [get_ports {mem_i_data[*] mem_i_wr_en mem_i_addr[*]}]
set_input_delay -clock mem_clk -min 0.0 [get_ports {mem_i_data[*] mem_i_wr_en mem_i_addr[*]}]
set_output_delay -clock mem_clk -max [expr {$IO_FRAC*$MEM_PERIOD}] [get_ports {mem_o_data[*]}]
set_output_delay -clock mem_clk -min $OUT_MIN_MEM [get_ports {mem_o_data[*]}]

# BOUNDARIES DAS BLACKBOXES (BB):

# Memoria, lado mem_clk
set_output_delay -clock mem_clk -max [expr {$TSU_FRAC*$MEM_PERIOD}] [get_pins {u_mem/mem_i_data[*] u_mem/mem_i_wr_en u_mem/mem_i_addr[*]}]
set_output_delay -clock mem_clk -min $OUT_MIN_MEM [get_pins {u_mem/mem_i_data[*] u_mem/mem_i_wr_en u_mem/mem_i_addr[*]}]
set_input_delay -clock mem_clk -max [expr {$TCO_FRAC*$MEM_PERIOD}] [get_pins {u_mem/mem_o_data[*]}]
set_input_delay -clock mem_clk -min 0.0 [get_pins {u_mem/mem_o_data[*]}]

# Memoria, lado sys_clk (AES):
set_output_delay -clock sys_clk -max [expr {$TSU_FRAC*$SYS_PERIOD}] [get_pins {u_mem/aes_addr_i[*] u_mem/aes_wdata_i[*] u_mem/aes_we_i}]
set_output_delay -clock sys_clk -min 0.0 [get_pins {u_mem/aes_addr_i[*] u_mem/aes_wdata_i[*] u_mem/aes_we_i}]
set_input_delay -clock sys_clk -max [expr {$TCO_FRAC*$SYS_PERIOD}] [get_pins {u_mem/aes_rdata_o[*]}]
set_input_delay -clock sys_clk -min 0.0 [get_pins {u_mem/aes_rdata_o[*]}]

# PLL (referencia clk):
set_output_delay -clock clk -max [expr {$TSU_FRAC*$CLK_PERIOD}] [get_pins {u_pll/enable_i u_pll/div_sel_i[*]}]
set_output_delay -clock clk -min 0.0 [get_pins {u_pll/enable_i u_pll/div_sel_i[*]}]
set_input_delay -clock clk -max [expr {$TCO_FRAC*$CLK_PERIOD}] [get_pins {u_pll/locked_o}]
set_input_delay -clock clk -min 0.0 [get_pins {u_pll/locked_o}]

set _data_in [remove_from_collection [all_inputs] [get_ports {clk spi_sclk mem_clk}]]
if {[catch {set_driving_cell -lib_cell NBUFFX2_RVT -pin Y $_data_in} _e]} {
  puts "AVISO(SDC): set_driving_cell nao aplicado: $_e"
}

set_load $LOAD_FF [get_ports spi_miso]
