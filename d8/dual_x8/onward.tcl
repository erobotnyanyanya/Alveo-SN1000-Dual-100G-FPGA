# Can also resume from a matching linked.dcp in this directory.
set d8dir [file dirname [file normalize [info script]]]
set impl [file normalize [file join $d8dir ../c4impl]]
set_param general.maxThreads 8
set black [get_cells -quiet -hier -filter {IS_BLACKBOX}]
puts "N6_BLACKBOXES [llength $black]"
if {[llength $black]} {error "Unresolved cells"}
source [file join $d8dir phy review.tcl]
puts "N6_LINK_PASS"
report_clocks -file clocks.rpt
check_timing -verbose -file check_timing.rpt
puts "N6_OPT_START [clock format [clock seconds]]"
opt_design
write_checkpoint opt.dcp
source [file join $impl post_opt.tcl]
source [file join $d8dir phy review.tcl]
puts "D8_POST_ROUTE_PASS"

