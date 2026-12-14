if {![info exists REPO]} { set REPO [file normalize [pwd]] }
if {![info exists RUN_NAME]} { set RUN_NAME run_div8 }
if {![info exists SYS_PERIOD]} { set SYS_PERIOD 4.0 }
if {![info exists LIB_NAME]} { set LIB_NAME saed32rvt_tt1p05v25c.db }

set TOP minisoc_top
set PDK_LIB /Tools/PDK/SAED32/EDK_Digital/lib/stdcell_rvt/db_nldm
set OUT $REPO/syn/results/$RUN_NAME; # netlist, .ddc e SDC final
set RPT $REPO/syn/reports/$RUN_NAME; # reports
set LOG $REPO/syn/logs/$RUN_NAME; # log do dc_shell
file mkdir $OUT
file mkdir $RPT
file mkdir $LOG

puts "Sintese: $RUN_NAME (sys_clk = $SYS_PERIOD ns)"

# BIBLIOTECA PDK:
if {![file exists $PDK_LIB/$LIB_NAME]} {
  puts "ERRO: a biblioteca nao foi encontrada: $PDK_LIB/$LIB_NAME"
  exit 1
}
set target_library [list $PDK_LIB/$LIB_NAME]
set LIB_BASE [file rootname $LIB_NAME]
set link_library [list * $PDK_LIB/$LIB_NAME]
define_design_lib WORK -path ./WORK

catch {set_app_var hdlin_check_no_latch true}

# LEITURA DO RTL:
source $REPO/syn/scripts/syn_files.tcl
if {![analyze -format sverilog $RTL_FILES]} { puts "ERRO: analyze falhou"; exit 1 }
elaborate $TOP
current_design $TOP
if {![link]} { puts "ERRO: link falhou"; exit 1 }
uniquify

# BLACKBOXES (BB):
set_dont_touch [get_cells {u_pll u_mem}]

check_design -summary > $RPT/check_design_pre.rpt
check_design >> $RPT/check_design_pre.rpt

# RESTRICOES:
source -echo -verbose $REPO/syn/sdc/minisoc_top.sdc
check_timing > $RPT/check_timing_pre.rpt

# SINTESE:
if {[catch {set _wires [get_cells {u_aes/u_core/u_shift_rows u_aes/u_core/u_inv_shift_rows}]
            set_ungroup $_wires
            puts "INFO(syn): hierarquias de fios dissolvidas: [sizeof_collection $_wires]"} _e]} {
  puts "AVISO(syn): set_ungroup nao aplicado: $_e"
}
# Limpeza da netlist:
set_fix_multiple_port_nets -all -buffer_constants
# Diagnostico: quantas celulas estao com dont_touch (esperado: so u_pll e u_mem):
if {[catch {puts "INFO(syn): celulas dont_touch = [sizeof_collection [get_cells -hierarchical * -filter {dont_touch==true}]]"} _e]} {
  puts "INFO(syn): contagem dont_touch indisponivel: $_e"
}
# O RTL usa copias iguais de sinais de controle (cada copia comanda 32 bits) para reduzir o fan-out, sem isto o DC pode fundir os flip-flops iguais e voltar a ter 1 sinal com 128 cargas:
set compile_enable_register_merging false
# -no_autoungroup:
compile_ultra -no_autoungroup

# SAIDAS:
change_names -rules verilog -hierarchy
write -format verilog -hierarchy -output $OUT/${TOP}_netlist.v
write -format ddc -hierarchy -output $OUT/${TOP}.ddc
write_sdc -nosplit $OUT/${TOP}.sdc

# REPORTS:
report_lib $LIB_BASE > $RPT/lib_info.rpt
check_design > $RPT/check_design.rpt
check_timing > $RPT/check_timing.rpt
report_clock -skew -attributes > $RPT/clocks.rpt
report_qor > $RPT/qor.rpt
report_area -hierarchy -nosplit > $RPT/area.rpt
report_reference -nosplit > $RPT/reference.rpt
report_constraint -all_violators -nosplit > $RPT/violators.rpt
report_timing -delay_type max -max_paths 10 -nosplit -input_pins > $RPT/timing_setup_top10.rpt
report_timing -delay_type min -max_paths 5 -nosplit > $RPT/timing_hold.rpt
foreach c {clk sys_clk spi_sclk mem_clk} {
  catch {report_timing -delay_type max -group $c -max_paths 3 -nosplit -input_pins > $RPT/timing_setup_$c.rpt}
}
# PIOR CAMINHO ATE CADA GRUPO DE REGISTRADORES DO AES (para decidir onde dividir a logica em estagios):
foreach {tag pat} {
  state u_aes/u_core/state_q_reg*/D
  rkq u_aes/u_core/u_key_exp/rk_q_reg*/D
  chain u_aes/chain_q_reg*/D
  ctr u_aes/ctr_q_reg*/D
  nblk u_aes/nblk_q_reg*/D
  blkin u_aes/blk_in_q_reg*/D
  blkout u_aes/blk_out_q_reg*/D
  keyq u_aes/key_q_reg*/D
  memw u_mem/aes_wdata_i*
} {
  catch {report_timing -delay_type max -to [get_pins $pat] -max_paths 1 -nosplit -input_pins > $RPT/path_$tag.rpt}
}
# POTENCIA ESTIMADA:
report_power -hierarchy -nosplit > $RPT/power.rpt

# VERIFICACOES AUTOMATICAS (LATCHES E BB'S):
set nlat [sizeof_collection [all_registers -level_sensitive]]
set nff [sizeof_collection [all_registers -edge_triggered]]
set f [open $RPT/summary.txt w]
puts $f "run=$RUN_NAME sys_clk_period_ns=$SYS_PERIOD lib=$LIB_NAME"
puts $f "latches_na_logica_sintetizada=$nlat"
puts $f "flip_flops=$nff"
close $f
puts "=== Latches na logica sintetizada: $nlat   Flip-flops: $nff ==="
puts "=== Fim da sintese. Resultados em $OUT ==="
exit 0
