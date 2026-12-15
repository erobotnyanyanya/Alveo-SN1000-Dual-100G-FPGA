# Invoke from the newly staged script/ directory. No HW Manager connection.
set n6_dir [file normalize [file join [file dirname [info script]] .]]
if {![file isfile ./n6_config.tcl] || [file exists ../build]} {
    error "Expect a fresh n6 staging directory, cwd must be its script/ subfolder"
}
source ./n6_config.tcl
set argv [list -board au45n -num_cmac_port 2 -num_phys_func 2 -num_qdma 2 \
    -min_pkt_len 64 -max_pkt_len 1518 -num_queue 512 -jobs 6 \
    -build_timestamp $n6_timestamp -bitstream_userid $n6_userid \
    -synth_ip 0 -impl 0 -post_impl 0 -sim 0]
set argc [llength $argv]
source ./build.tcl
update_compile_order -fileset sources_1
report_ip_status -file ../ip_status.txt
foreach ip {d8_host0 d8_host1 qdma_no_sriov_1 cmac_usplus_0 cmac_usplus_1 system_management_wiz} {
    set obj [get_ips $ip]
    if {[llength $obj] != 1 || [get_property IS_LOCKED $obj]} {error "Missing/locked $ip"}
    puts "N6_IP $ip [get_property IPDEF $obj]"
}
puts "N6_PROJECT [get_property GENERIC [current_fileset]]"
close_project

