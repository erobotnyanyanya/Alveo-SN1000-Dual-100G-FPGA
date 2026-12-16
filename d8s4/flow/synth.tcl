# Generate and synthesize the IPs and the shell. No bitstream or device commands.
if {![file isfile ../manifest.json] || ![file isfile ./n6_config.tcl]} {error "Must be in an N6 stage's script directory"}
open_project [file normalize ../build/au45n/open_nic_shell/open_nic_shell.xpr]
set_param general.maxThreads 8
update_compile_order -fileset sources_1
foreach ip [get_ips -quiet box*] {generate_target synthesis $ip}
set run [get_runs synth_1]
if {[get_property PROGRESS $run] ne "100%"} {
    launch_runs synth_1 -jobs 2
    wait_on_run synth_1
}
if {![string match "synth_design Complete*" [get_property STATUS $run]] ||
    [get_property NEEDS_REFRESH $run]} {error "Incomplete or stale synthesis"}
# Leave IP constraint loading to link_design in the next process.
set output [get_property DIRECTORY $run]
foreach ext {dcp tcl} {
    if {![file isfile [file join $output open_nic_shell.$ext]]} {error "Missing synth_1 $ext"}
}
close_project
puts "N6_SYNTH_PASS"
