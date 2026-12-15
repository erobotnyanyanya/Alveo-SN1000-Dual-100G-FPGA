# May be sourced after open_checkpoint opt.dcp, in the run's output directory.
set impl [file dirname [file normalize [info script]]]
set_param general.maxThreads 8
source [file join $impl gtm_control_cdc.tcl]
if {[dict size $buses] != 48} {error "Wrong GTM bus count"}
dict for {counter regs} $buses {
    if {[llength $regs]!=48} {error "Incomplete 48-bit bus $counter"}
}
proc n6_check_domain {group cells wanted} {
    set pins [get_pins -of_objects $cells -filter {REF_PIN_NAME == C}]
    set srcs [get_clocks -quiet -of_objects $pins]
    puts "N6_GTM_DOMAIN $group count=[llength $cells] C=[llength $pins] clock=$srcs expected=$wanted"
    if {[llength $pins] != [llength $cells] || [llength $srcs]!=1 || [get_property NAME $srcs] ne [get_property NAME $wanted]} {
        error "Unexpected clock on $group"
    }
}
n6_check_domain samples $samples $drpclk
n6_check_domain controls $controls $rxclk
if {[llength [get_cells -quiet -hier -filter {IS_BLACKBOX}]]} {error "Unimplemented debug IP after opt"}
puts "N6_PLACE_START [clock format [clock seconds]]"
place_design -directive Explore
write_checkpoint placed.dcp
source [file join $impl post_place.tcl]
