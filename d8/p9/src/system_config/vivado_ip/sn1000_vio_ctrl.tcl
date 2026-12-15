create_ip -name vio -vendor xilinx.com -library ip -version 3.0 -module_name sn1000_vio_ctrl -dir ${ip_build_dir}
set_property -dict {CONFIG.C_NUM_PROBE_IN 1 CONFIG.C_PROBE_IN0_WIDTH 32 CONFIG.C_NUM_PROBE_OUT 1 CONFIG.C_PROBE_OUT0_WIDTH 10 CONFIG.C_PROBE_OUT0_INIT_VAL 0xC} [get_ips sn1000_vio_ctrl]
