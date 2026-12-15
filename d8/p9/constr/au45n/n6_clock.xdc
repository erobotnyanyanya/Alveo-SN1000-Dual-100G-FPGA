set_property -dict {PACKAGE_PIN AK23 IOSTANDARD LVDS} [get_ports sysclk_300_p]
set_property -dict {PACKAGE_PIN AL23 IOSTANDARD LVDS} [get_ports sysclk_300_n]
create_clock -name n6_sysclk -period 3.333 [get_ports sysclk_300_p]
