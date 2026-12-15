# Generate and synthesize the IPs and the shell. No bitstream or device commands.
if {![file isfile ../manifest.json] || ![file isfile ./n6_config.tcl]} {error "Must be in an N6 stage's script directory"}
set n6_root [file dirname [file normalize [info script]]]
open_project [file normalize ../build/au45n/open_nic_shell/open_nic_shell.xpr]
set_param general.maxThreads 8
update_compile_order -fileset sources_1
foreach ip [get_ips -quiet box*] {generate_target synthesis $ip}
set run [get_runs synth_1]
set jobs 2
if {[llength $argv]==1 && [lindex $argv 0] eq "retry_failed_ip"} {
    set jobs 2
    if {[get_property PROGRESS $run] eq "100%" || [get_property PROGRESS [get_runs impl_1]] ni {"0%" ""}} {
        error "Use retry_failed_ip only for an incomplete fresh synthesis"
    }
    puts "N6_RETRY_TOP [get_property STATUS $run]"
    reset_run $run
    foreach ip [get_runs -quiet *_synth_1] {
        set name [get_property NAME $ip]
        set where [get_property DIRECTORY $ip]
        if {![file exists [file join $where .vivado.error.rst]]} {continue}
        puts "N6_RETRY_IP $name [get_property STATUS $ip]"
        if {[file exists [file join $where runme.log]]} {
            file copy [file join $where runme.log] [file join .. [format "%s_%s.failed" $name [clock seconds]]]
        }
        reset_run $ip
    }
}
if {[get_property PROGRESS $run] eq "100%" && [get_property NEEDS_REFRESH $run]} {
    if {[get_property PROGRESS [get_runs impl_1]] ni {"0%" ""}} {error "Already implemented, use a fresh stage"}
    reset_run synth_1
}
if {[string match "*ERROR*" [get_property STATUS $run]]} {error "Review failed synthesis before retry"}
if {[get_property PROGRESS $run] ne "100%"} {
    launch_runs synth_1 -jobs $jobs
    wait_on_run synth_1
}
foreach r [get_runs *synth*] {puts "N6_RUN $r [get_property STATUS $r]"}
if {![string match "synth_design Complete*" [get_property STATUS $run]]} {error "Incomplete synthesis"}
open_run synth_1
report_utilization -hierarchical -hierarchical_depth 3 -file ../utilization.rpt
foreach {ref n} {n6_monitor* 2 n6_rx_limit* 2 cmac_usplus_0 1 cmac_usplus_1 1 d8_host0 1 d8_host1 1 qdma_no_sriov_1 1} {
    set cells [get_cells -quiet -hier -filter "REF_NAME =~ $ref || ORIG_REF_NAME =~ $ref"]
    puts "N6_NETLIST $ref [llength $cells] $cells"
    if {[llength $cells]!=$n} {error "Review count of $ref"}
}
set black [get_cells -quiet -hier -filter {IS_BLACKBOX}]
if {[llength $black]>1 || ([llength $black]==1 && [get_property NAME $black] ne "dbg_hub")} {error "Review pre-implementation black boxes: $black"}
puts "C4_SYNTH_DEFERRED_DEBUG $black"
puts "N6_SYNTH_PASS"
close_project


