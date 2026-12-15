create_ip -name jtag_axi -vendor xilinx.com -library ip -version 1.2 -module_name trace_axi -dir ${ip_build_dir}
set_property -dict {CONFIG.PROTOCOL 0 CONFIG.M_AXI_DATA_WIDTH 32 CONFIG.M_AXI_ID_WIDTH 1} [get_ips trace_axi]
