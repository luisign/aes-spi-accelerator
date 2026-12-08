# Lista de arquivos RTL para a sintese:
set RTL_FILES [list \
  $REPO/rtl/minisoc_aes/minisoc_aes_sbox.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_inv_sbox.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_sub_bytes.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_shift_rows.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_mix_columns.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_add_round_key.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_inv_sub_bytes.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_inv_shift_rows.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_inv_mix_columns.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_key_exp.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_dp.sv \
  $REPO/rtl/minisoc_aes/minisoc_aes_top.sv \
  $REPO/rtl/minisoc_spi/minisoc_spi.sv \
  $REPO/syn/rtl_bb/minisoc_pll_mock_bb.sv \
  $REPO/syn/rtl_bb/minisoc_memory_bb.sv \
  $REPO/rtl/minisoc_top.sv \
]
