set impl [file dirname [file normalize [info script]]]
set_param general.maxThreads 8
puts "N6_ROUTE_START [clock format [clock seconds]]"
route_design -directive NoTimingRelaxation
write_checkpoint first_route.dcp
report_timing_summary -file first_route.rpt
phys_opt_design -directive Explore
write_checkpoint routed.dcp
source [file join $impl signoff.tcl]
