# Start in p13/r4. No prior routed checkpoint is required.
set sc [file dirname [file normalize [info script]]]
set d8dir [file normalize [file join $sc ../../d8/dual_x8]]
set stage [file normalize ..]
if {[file tail $stage] ne "p13" || [file tail [pwd]] ne "r4"} {error "Expected p13/r4"}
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
    # The diagnostic management unit replaces the unused CMS subsystem.
    if {$name eq "cms_subsystem_0"} {continue}
    lappend names $name
    read_ip -quiet $ip
}
close $f
puts "D8_ALL_IP $names"
foreach core {d8_host0 d8_host1 qdma_no_sriov_1 system_management_wiz cmac_usplus_0 cmac_usplus_1 sn1000_vio_status sn1000_vio_optical sn1000_vio_ctrl trace_axi qdma_subsystem_axi_cdc clk_wiz_50Mhz qdma_subsystem_c2h_ecc} {
    if {[llength [lsearch -all -exact $names $core]]!=1} {error "Review $core"}
}
foreach name {pins timing n6_clock} {read_xdc -unmanaged [file join $xdir $name.xdc]}
read_xdc [file join $xdir general.xdc]
read_xdc [file join $b run_params.xdc]
puts "N6_LINK_START [clock format [clock seconds]]"
link_design -top open_nic_shell -part xcu26-vsva1365-2L-e
# Mirror the post-synthesis checks in this fresh process, before optimization.
# open_run in the original process can fault while reading an IP constraint.
report_utilization -hierarchical -hierarchical_depth 3 -file pre_opt_utilization.rpt
foreach {ref n} {n6_monitor* 2 n6_rx_limit* 2 cmac_usplus_0 1 cmac_usplus_1 1 d8_host0 1 d8_host1 1 qdma_no_sriov_1 1} {
    set cells [get_cells -quiet -hier -filter "REF_NAME =~ $ref || ORIG_REF_NAME =~ $ref"]
    puts "S4_NETLIST $ref [llength $cells] $cells"
    if {[llength $cells]!=$n} {error "Review count of $ref"}
}
set black [get_cells -quiet -hier -filter {IS_BLACKBOX}]
if {[llength $black]>1 || ([llength $black]==1 && [get_property NAME $black] ne "dbg_hub")} {error "Check black boxes: $black"}
set guards [get_cells -quiet -hier -filter {ORIG_REF_NAME =~ d8_marker* || REF_NAME =~ d8_marker*}]
if {[llength $guards] != 2} {error "Expected two independent D8S4 marker controllers"}
puts "S4_MARKERS $guards"
puts "S4_PREOPT_NETLIST_OK $black"
foreach obj {mgmt/diagnostics/history board_inst/monitor/history} {
    if {[llength [get_cells -quiet $obj]] != 1} {error "Missing debug cell $obj"}
}
if {[llength [get_cells -quiet -hier -filter {NAME =~ *cms_subsystem_wrapper_inst*}]]} {
    error "Unexpected second satellite controller"
}
set c [get_clocks -of_objects [get_pins mgmt/diagnostics/history/aclk]]
if {[llength $c]!=1 || abs([get_property PERIOD $c]-20.0)>0.01} {error "GPR2 must run at 50 MHz"}
puts "D8S4_LINK_OK clock=$c"
set impl [file normalize [file join $d8dir ../c4impl]]
source [file join $impl hub.tcl]
write_checkpoint linked.dcp
source [file join $d8dir onward.tcl]
source [file join $sc ../../d8s3/flow/audit_rx.tcl]
puts "D8S4_ROUTE_DONE"
