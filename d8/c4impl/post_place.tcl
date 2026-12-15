set impl [file dirname [file normalize [info script]]]
set_param general.maxThreads 8
proc n6_sites {} {
    foreach {dual expected} {0 GTM_DUAL_X0Y1 1 GTM_DUAL_X0Y0} {
        set c [get_cells -quiet -hier -filter "NAME =~ *cmac_wrapper_inst/cmac_inst/*/dual$dual/gtm_dual_inst"]
        if {[llength $c]!=1 || [get_property LOC $c] ne $expected} {error "Bad placement for GTM dual$dual"}
        puts "N6_PLACED_GTM dual$dual [get_property LOC $c]"
    }
}
n6_sites
report_timing_summary -file placed.rpt
phys_opt_design -directive AggressiveExplore
write_checkpoint phys.dcp
source [file join $impl route.tcl]
