# Fresh process, no changes to timing constraints or to the checkpoint.
if {[file tail [pwd]] ni {r4 r5 r6} || ![regexp {^sw[1-9][0-9]?$} [file tail [file normalize ..]]]} { error "Wrong directory" }
set python [lindex $argv 0]
set_param general.maxThreads 8
set digest [exec $python -I -B -c {import hashlib; print(hashlib.file_digest(open('routed.dcp','rb'),'sha256').hexdigest())}]
puts "S3_REOPEN $digest"
open_checkpoint routed.dcp
if {![regexp -nocase {^(0x|32'h)44394631$} [get_property BITSTREAM.CONFIG.USERID [current_design]]]} {error "Not D9F1"}
report_route_status -ignore_cache -file restored_route.rpt
foreach {status expect} {ROUTED_FULLY 1 ERRORS_IN_ROUTES 0} {
    set observed [report_route_status -boolean_check $status]
    if {$observed != $expect} {error "Routing state $status $observed"}
    puts "S3_ROUTE $status $observed"
}
report_clock_utilization -file restored_clocks.rpt
report_clocks -file restored_periods.rpt
set netfile [open restored_global.tsv w]
set count 0
foreach net [get_nets -quiet -hierarchical -filter {TYPE == GLOBAL_CLOCK || TYPE == REGIONAL_CLOCK || TYPE == CLOCK}] {
    puts $netfile "[get_property TYPE $net]\t[get_property ROUTE_STATUS $net]\t[get_property NAME $net]"
    incr count
}
close $netfile
puts "S3_CLOCK_NETS $count"
report_timing_summary -report_unconstrained -max_paths 6 -file restored_timing.rpt
check_timing -verbose -file restored_check.rpt
report_bus_skew -file restored_bus_skew.rpt
report_pulse_width -file restored_pulse_width.rpt
report_drc -file restored_drc.rpt
set reports_failed [catch {exec $python -I -B [file join [file dirname [info script]] audit.py] [pwd]} summary]
puts $summary
foreach port {0 1} {
    foreach dir {rx tx} {
        set scope [format {^cmac_port\[%d\]\.ep/mac_pipe\[[0-9]+\]\.%s/.*} $port $dir]
        set key "EP${port}_[string toupper $dir]"
        set regs($key) [get_cells -hierarchical -quiet -regexp $scope -filter {IS_SEQUENTIAL == 1}]
        puts "S3_${key}_REGS [llength $regs($key)]"
        if {![llength $regs($key)]} {error "Missing MAC registers $key"}
    }
}
foreach kind {max min} {
    set p [get_timing_paths -delay_type $kind -max_paths 1]
    if {[llength $p]!=1 || [get_property SLACK $p]<0} {error "Timing failure $kind"}
    puts "S3_RESTORED_SLACK $kind [get_property SLACK $p]"
    foreach key [lsort [array names regs]] {
        foreach side {from to} {
            set paths [get_timing_paths -delay_type $kind -$side $regs($key) -max_paths 1]
            if {[llength $paths]!=1 || [get_property SLACK $paths]<0} {error "Timing failure $key $side $kind"}
            puts "S3_$key $side $kind [get_property SLACK $paths]"
        }
    }
}
# Verify marker controllers inherited from P13.
foreach port {0 1} {
    set scope [format {^cmac_port\[%d\]\.ep/c2h_inst/marker_fsm/.*} $port]
    set ff [get_cells -hierarchical -quiet -regexp $scope -filter {IS_SEQUENTIAL == 1}]
    set n [llength $ff]
    if {$n<25} {error "Review S4 marker FFs $port count $n"}
    set pins [get_pins -quiet -of_objects $ff -filter {REF_PIN_NAME == C}]
    if {[llength $pins]!=$n} {error "Review S4 marker clock pins $port"}
    set clk [lsort -unique [get_clocks -quiet -of_objects $pins]]
    set expected [format {axis_aclk[%d]} $port]
    if {[llength $clk]!=1 || [lindex $clk 0] ne $expected} {error "Review S4 marker clock $port $clk"}
    set period [get_property PERIOD [get_clocks -quiet -of_objects [lindex $pins 0]]]
    if {abs($period - 4.0)>0.0001} {error "Wrong S4 marker clock period $port $period"}
    puts "S4_MARKER_CLOCK $port $n $expected $period"
    foreach kind {max min} {
        foreach side {from to} {
            set paths [get_timing_paths -delay_type $kind -$side $ff -max_paths 1]
            if {[llength $paths]!=1 || [get_property SLACK $paths]<0} {error "Review S4 marker timing $port $side $kind"}
            puts "S4_MARKER_PATH $port $side $kind [get_property SLACK $paths] [get_property STARTPOINT_PIN $paths] [get_property ENDPOINT_PIN $paths]"
        }
    }
}
puts "S3_CLOCK_REPORTS_DONE $digest"


set fabric_ff [get_cells -quiet -hierarchical -regexp {^fabric/.*} -filter {IS_SEQUENTIAL == 1}]
if {![llength $fabric_ff]} {error "Empty packet switch"}
set clk [lsort -unique [get_clocks -quiet -of_objects [get_pins -quiet -of_objects $fabric_ff -filter {REF_PIN_NAME == C}]]]
set clock_target [exec $python -I -B -c {import json; print(json.load(open('../manifest.json')).get('switch_clock','board'))}]
if {$clock_target eq "cmac1"} {
    set exp_period 3.10303
    set local_ep [get_cells -hier -quiet -regexp {^cmac_port\[1\]\.cmac_subsystem_inst/cmac_wrapper_inst/ticks_reg\[.*} -filter {IS_SEQUENTIAL == 1}]
    set local_clks [lsort -unique [get_clocks -quiet -of_objects [get_pins -of_objects $local_ep -filter {REF_PIN_NAME == C}]]]
    if {![llength $local_ep] || $local_clks ne $clk || [llength [get_clocks -quiet raw_fabric]]} {
        error "Switch not sharing CMAC1 clock: $local_clks $clk"
    }
    puts "D9_CMAC1_SHARED_CLOCK $clk"
} elseif {$clock_target eq "board"} {
    set exp_period 3.33333
    if {$clk ne "raw_fabric"} {error "Unrecognized switch clock $clk"}
} else {error "Unknown clock source"}
if {[llength $clk]!=1 || abs([get_property PERIOD [get_clocks $clk]] - $exp_period)>0.001} {error "Switch clock $clk"}
puts "D9_SWITCH_CLOCK $clk [llength $fabric_ff] [get_property PERIOD [get_clocks $clk]]"
foreach kind {max min} {
    foreach side {from to} {
        set path [get_timing_paths -delay_type $kind -$side $fabric_ff -max_paths 1]
        if {[llength $path]!=1 || [get_property SLACK $path]<0} {error "Timing failure fabric $side $kind"}
        puts "D9_SWITCH_SLACK $kind $side [get_property SLACK $path]"
    }
}
if {$reports_failed} {error "D9 reports need review: $summary"}
puts "D9_AUDIT_DONE $digest"
