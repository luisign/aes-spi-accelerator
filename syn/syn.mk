# ALVOS DE SINTESE:
# make syn_run_div1 - PLL /1 sys_clk = 2 GHz (0,5 ns) - gera results/, reports/, logs/ em syn/<pasta>/run_div1/
# make syn_run_div2 - PLL /2 sys_clk = 1 GHz (1,0 ns) - gera run_div2/
# make syn_run_div4 - PLL /4 sys_clk = 500 MHz (2,0 ns) - gera run_div4/
# make syn_run_div8 - PLL /8 sys_clk = 250 MHz (4,0 ns) - gera run_div8/
# make syn_all - sintetiza as quatro rodadas
# make syn_clean - apaga syn/work e as pastas run_div(...) de results, reports e logs
# clk (2 GHz), spi_sclk (25 MHz) e mem_clk (200 MHz) sao iguais em todas as rodadas

SYN_DIR := syn

define SYN_RULE
.PHONY: syn_$(1)
syn_$(1):
	@mkdir -p $(SYN_DIR)/work/$(1) $(SYN_DIR)/results/$(1) $(SYN_DIR)/reports/$(1) $(SYN_DIR)/logs/$(1)
	@cd $(SYN_DIR)/work/$(1) && $(SNPS_ENV) && set -o pipefail && \
	  dc_shell -f $(CURDIR)/$(SYN_DIR)/scripts/run_syn.tcl \
	    -x "set REPO $(CURDIR); set RUN_NAME $(1); set SYS_PERIOD $(2)" \
	  | tee $(CURDIR)/$(SYN_DIR)/logs/$(1)/dc_shell.log
	@if grep -q "^Error:" $(SYN_DIR)/logs/$(1)/dc_shell.log; then \
	  echo "[syn] $(1): FAIL (Error: no log)"; exit 1; \
	else echo "[syn] $(1): concluido. Resumo: $$$$(cat $(SYN_DIR)/reports/$(1)/summary.txt | tr '\n' ' ')"; fi
endef

$(eval $(call SYN_RULE,run_div1,0.5))
$(eval $(call SYN_RULE,run_div2,1.0))
$(eval $(call SYN_RULE,run_div4,2.0))
$(eval $(call SYN_RULE,run_div8,4.0))

.PHONY: syn_all syn_clean
syn_all: syn_run_div1 syn_run_div2 syn_run_div4 syn_run_div8

syn_clean:
	rm -rf $(SYN_DIR)/work $(SYN_DIR)/results $(SYN_DIR)/reports/run_* $(SYN_DIR)/logs/run_*
