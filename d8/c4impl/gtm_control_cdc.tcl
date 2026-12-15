# GTM controller DRP/FEC telemetry boundary (Vivado 2026.1 generated IP).
# The 125 MHz DRP clock and RXPROGDIVCLK are asynchronous. Do not time their
# relative edge phase and do not cut entire clock groups (Taxi FIFO bounds remain).
# Netlist inspection: bitCountSample0 -> bitCountSample1 in DRP domain;
# rst_sync1 -> rst_sync2. AMD's controller XDC already waives CDC-11 for
# counter reset synchronizers and CDC-1 for static FEC-enable/reset controls.
set gtm {cmac_port[0].cmac_subsystem_inst/cmac_wrapper_inst/cmac_inst/inst/i_cmac_usplus_0_gtm/inst}
set rxclk [get_clocks -of_objects [get_pins ${gtm}/dual0/gtm_dual_inst/CH1_RXPROGDIVCLK]]
# This DRP control register uses the 125 MHz QDMA management clock.
set drp_pin [get_pins [format {%s/u_gtm_cntrl/inst/gen_inst.gen_cntrl.u_dual0_dmon_regs/gtm_channel_regs_inst/reg_710/I_EN_CTL_EQ1.U_CTL/drp_reg_reg[0]/C} $gtm]]
set drpclk [get_clocks -of_objects $drp_pin]
if {[llength $rxclk]!=1 || [llength $drpclk]!=1} {error "Unexpected GTM clock topology"}
set rx_period [get_property PERIOD $rxclk]
set drp_period [get_property PERIOD $drpclk]
if {abs($rx_period - 2.482) > 0.01 || abs($drp_period - 8.0) > 0.01} {error "Unexpected RX/DRP periods: $rx_period / $drp_period"}
set samples [get_cells -hier -filter {NAME =~ *u_gtm_cntrl*/*u_fec_accum/*_counter/bitCountSample0_reg*}]
set resets [get_cells -hier -filter {NAME =~ *u_gtm_cntrl*/*u_fec_accum/*_counter/rst_sync1_reg}]
set controls [get_cells -hier -filter {NAME =~ *u_gtm_cntrl*/*u_fec_accum/ch*_fec_en_reg || NAME =~ *u_gtm_cntrl*/*u_fec_accum/ch*_rx_cnt_rst_reg}]
if {[llength $samples]!=2304 || [llength $resets]!=48 || [llength $controls]!=16} {
    error "Review GTM CDC topology: samples=[llength $samples] resets=[llength $resets] controls=[llength $controls]"
}
set_max_delay -datapath_only $rx_period -from $rxclk -to $samples
set_max_delay -datapath_only $rx_period -from $rxclk -to $resets
set_max_delay -datapath_only $drp_period -from $drpclk -to $controls
set buses [dict create]
foreach reg $samples {dict lappend buses [get_property PARENT $reg] $reg}
dict for {counter regs} $buses {
    set data_pins [get_pins -of_objects $regs -filter {REF_PIN_NAME == D}]
    set starts [all_fanin -flat -startpoints_only -to $data_pins]
    if {[llength $starts]==0} {error "No telemetry source pins for $counter"}
    set_bus_skew $rx_period -from $starts -to $data_pins
}
puts "GTM_CDC_BOUNDS=samples:[llength $samples],resets:[llength $resets],controls:[llength $controls],buses:[dict size $buses],rx_ns:$rx_period,drp_ns:$drp_period"
