# D8 implementation. Run in n6/<stage>/r4 after IP generation + synthesis.
set d8dir [file dirname [file normalize [info script]]]
set stage [file normalize ..]
set b [file join $stage build au45n]
set proj [file join $b open_nic_shell]
set topdir [file join $proj open_nic_shell.runs synth_1]
set xdir [file join $stage constr au45n]
if {[file exists linked.dcp]} {error "Use a clean output directory"}
set_param general.maxThreads 8
create_project -in_memory -part xcu26-vsva1365-2L-e
set_property design_mode GateLvl [current_fileset]
set_property XPM_LIBRARIES {XPM_CDC XPM_FIFO XPM_MEMORY} [current_project]
add_files -quiet [file join $topdir open_nic_shell.dcp]
set f [open [file join $topdir open_nic_shell.tcl] r]
set names {}
while {[gets $f line]>=0} {
    if {![regexp {^read_ip -quiet (.+\.xci)$} $line -> ip]} {continue}
    if {[string first "$b/" [file normalize $ip]] != 0 || ![file isfile $ip]} {error "Bad XCI: $ip"}
    set name [file rootname [file tail $ip]]
    if {$name in {qdma_no_sriov axi_stream_pipeline}} {error "Unexpected host core $name"}
    lappend names $name
    read_ip -quiet $ip
}
close $f
puts "D8_ALL_IP $names"
foreach core {d8_host0 d8_host1 qdma_no_sriov_1 system_management_wiz cmac_usplus_0 cmac_usplus_1 sn1000_vio_status sn1000_vio_optical sn1000_vio_ctrl trace_axi qdma_subsystem_axi_cdc cms_subsystem_0 qdma_subsystem_c2h_ecc} {
    if {[llength [lsearch -all -exact $names $core]]!=1} {error "Review $core"}
}
foreach name {pins timing n6_clock} {read_xdc -unmanaged [file join $xdir $name.xdc]}
read_xdc [file join $xdir general.xdc]
read_xdc [file join $b run_params.xdc]
puts "N6_LINK_START [clock format [clock seconds]]"
link_design -top open_nic_shell -part xcu26-vsva1365-2L-e
set impl [file normalize [file join $d8dir ../c4impl]]
source [file join $impl hub.tcl]
write_checkpoint linked.dcp
source [file join $d8dir onward.tcl]

