# Recheck timing and part identity after reopening the routed checkpoint.
set sc [file dirname [file normalize [info script]]]
set impl [file normalize [file join $sc ../../d8/dual_x8]]
if {[llength $argv]!=1 || ![regexp {^[a-f0-9]{64}$} [lindex $argv 0]]} {
    error "Invoke through d8s4/build.py after route validation"
}
puts "D8S4_ROUTED_SHA256 [lindex $argv 0]"
set_param general.maxThreads 8
open_checkpoint routed.dcp
if {[llength [get_cells -quiet -hier -filter {REF_NAME == axi_lite_clock_converter || ORIG_REF_NAME == axi_lite_clock_converter}]]} {
    error "Unexpected legacy AXI-Lite converter in D8"
}
source [file join $impl phy review.tcl]
set ident [get_property BITSTREAM.CONFIG.USERID [current_design]]
if {![regexp -nocase {^(?:0x|32'h)(44385334)$} $ident -> uid] || ![string equal -nocase [get_property PART [current_design]] "xcu26-vsva1365-2L-e"]} {
    error "Unexpected candidate id or part"
}
set uid [string tolower $uid]
foreach {i expect} {0 GTM_DUAL_X0Y1 1 GTM_DUAL_X0Y0} {
    set c [get_cells -quiet -hier -filter "NAME =~ *cmac_wrapper_inst/cmac_inst/*/dual$i/gtm_dual_inst"]
    if {[llength $c]!=1 || [get_property LOC $c] ne $expect} {error "Unexpected restored GTM dual$i"}
}
foreach t {max min} {
    set p [get_timing_paths -delay_type $t -max_paths 1]
    if {[llength $p]!=1 || [get_property SLACK $p]<0} {error "Check $t path"}
}
foreach {p rx} {CONFIG_MODE {^SPIx4$} BITSTREAM.CONFIG.SPI_BUSWIDTH {^4$} BITSTREAM.CONFIG.SPI_32BIT_ADDR {^(YES|TRUE|1)$} BITSTREAM.CONFIG.SPI_FALL_EDGE {^(YES|TRUE|1)$} BITSTREAM.CONFIG.CONFIGRATE {^72\.9}} {
    set val [get_property $p [current_design]]
    puts "C4_SPI $p $val"
    if {![regexp -nocase $rx $val]} {error "unexpected $p"}
}
write_debug_probes [format "n6_%s_lab.ltx" $uid]
write_bitstream [format "n6_%s_lab.bit" $uid]
puts "N6_LOCAL_BIT_DONE $ident"
