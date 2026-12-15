# Generate evidence even if signoff fails. No bit generation or hardware calls.
set impl [file dirname [file normalize [info script]]]
puts "N6_REPORTS_START [clock format [clock seconds]]"
report_route_status -file route_status.rpt
report_timing_summary -report_unconstrained -max_paths 6 -file timing.rpt
report_bus_skew -file bus_skew.rpt
report_pulse_width -file pulse_width.rpt
report_drc -file drc.rpt
report_utilization -file utilisation.rpt
report_clocks -file final_clocks.rpt
check_timing -verbose -file final_check.rpt
report_io -file io.rpt
report_exceptions -file exceptions.rpt
report_cdc -file cdc.rpt
set f [open boundaries.txt w]
foreach pin {{pcie_rstn[0]} {pcie_rstn[1]} {satellite_gpio[0]} {satellite_gpio[1]} satellite_uart_0_rxd} {
    set pad [get_ports -quiet $pin]
    if {![llength $pad]} {puts $f "absent $pin"; continue}
    set targets [all_fanout -quiet -flat -endpoints_only -from $pad]
    puts $f "$pin endpoints=[llength $targets]"
    foreach p $targets {puts $f "  $p"}
}
foreach {dual expected} {0 GTM_DUAL_X0Y1 1 GTM_DUAL_X0Y0} {
    set c [get_cells -quiet -hier -filter "NAME =~ *cmac_wrapper_inst/cmac_inst/*/dual$dual/gtm_dual_inst"]
    if {[llength $c]!=1 || [get_property LOC $c] ne $expected} {error "Bad final GTM dual$dual"}
    puts $f "GTM dual$dual [get_property LOC $c]"
}
puts $f "USERID [get_property BITSTREAM.CONFIG.USERID [current_design]]"
foreach type {max min} {
    set path [get_timing_paths -delay_type $type -max_paths 1]
    if {![llength $path]} {error "No $type path"}
    set slack [get_property SLACK $path]
    puts "N6_SLACK $type $slack ns"
    puts $f "SLACK $type $slack"
}
# Handshake data must have a timing path through the XPM constraints on each CMAC.
foreach i {0 1} {
    set pfx [format {cmac_port[%d].cmac_subsystem_inst/} $i]
    set dests [get_cells -hier -quiet -filter "NAME =~ *transfer/dest_hsdata_ff_reg*"]
    set dlist {}
    foreach c $dests {
        if {[string first $pfx [get_property NAME $c]]==0} {lappend dlist $c}
    }
    puts $f "transfer$i dest=[llength $dlist]"
    if {[llength $dlist]} {
        report_timing -to $dlist -delay_type max -max_paths 5 -file transfer$i.rpt
    }
}
close $f
report_cdc -details -file cdc_details.rpt
report_methodology -file methodology.rpt
puts "N6_REPORTS_DONE [clock format [clock seconds]]"
