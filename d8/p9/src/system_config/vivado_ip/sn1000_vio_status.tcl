create_ip -name vio -vendor xilinx.com -library ip -version 3.0 -module_name sn1000_vio_status -dir ${ip_build_dir}
set_property -dict {CONFIG.C_NUM_PROBE_IN 3 CONFIG.C_PROBE_IN0_WIDTH 80 CONFIG.C_PROBE_IN1_WIDTH 256 CONFIG.C_PROBE_IN2_WIDTH 192 CONFIG.C_NUM_PROBE_OUT 0} [get_ips sn1000_vio_status]
