set taxi [file join $impl taxi]
read_xdc -unmanaged [file join $taxi taxi_sync_reset.tcl]
read_xdc -unmanaged [file join $taxi taxi_sync_signal.tcl]
set hub [get_debug_cores -quiet dbg_hub]
set sm [get_cells -hier -quiet -filter {REF_NAME == SYSMONE4}]
puts "C4_HUB $hub sysmon=$sm"
if {[llength $hub]!=1 || [llength $sm]!=1} {error "Missing debug hub or SysMon"}
set clkpin [get_pins $sm/DCLK]
set allsegs [get_nets -segments -of_objects $clkpin]
set dclk [get_clocks -of_objects $clkpin]
set conn [get_nets -quiet n6_opt_clk]
puts "C4_DCLK $dclk [get_property PERIOD $dclk] ns, INIT42=[get_property INIT_42 $sm] conn=$conn"
if {[llength $conn]!=1} {set conn [get_nets -of_objects $clkpin]}
if {[llength $conn]!=1 || [lsearch -exact $allsegs $conn]<0 || [llength $dclk]!=1 ||
    abs([get_property PERIOD $dclk]-8.0)>0.01 || ![regexp {1900$} [get_property INIT_42 $sm]]} {
    error "Check independent readout clock and ADC divider"
}
set_property C_CLK_INPUT_FREQ_HZ 125000000 $hub
connect_debug_port dbg_hub/clk $conn
implement_debug_core
puts "C4_DEBUG_IMPLEMENTED $conn"
