# Independently audit paths flagged by methodology after restoring the routed checkpoint.
# Do not change any clocks, exceptions, or constraints.
set_param general.maxThreads 8
open_checkpoint routed.dcp
set f [open methodology.rpt r]
set data [read $f]
close $f
set groups {}
foreach line [split $data \n] {
    if {![regexp {^There is a large setup violation of (-?[0-9.]+) ns between (\S+/CORECLK) \(clocked by (\S+)\) and (\S+) \(clocked by (\S+)\)\.} $line -> original src clks dst clkd]} {continue}
    if {[dict exists $groups $src $dst]} {error "Duplicate $dst"}
    dict set groups $src $dst [list $original $clks $clkd]
}
if {[dict size $groups]!=3} {error "Expected all three QDMA cores"}
set f [open methodology_recheck.tsv w]
puts $f "methodology_ns\tpost_route_ns\tlaunch\tcapture\tstart\tend"
set total 0
dict for {src records} $groups {
    set ends [dict keys $records]
    set pins [get_pins -quiet $ends]
    if {[llength $pins]!=[llength $ends]} {error "Missing endpoints $src"}
    set start [get_pins $src]
    set paths [get_timing_paths -delay_type max -from $start -to $pins -max_paths [llength $pins] -nworst 1]
    set seen {}
    set worst 1e6
    foreach path $paths {
        set end [get_property ENDPOINT_PIN $path]
        lassign [dict get $records $end] initial launch capture
        if {[get_property STARTPOINT_PIN $path] ne $src || [get_property STARTPOINT_CLOCK $path] ne $launch ||
            [get_property ENDPOINT_CLOCK $path] ne $capture} {error "Unexpected clock or path on $end"}
        set ns [get_property SLACK $path]
        if {![string is double -strict $ns] || $ns<0} {error "Check $end slack $ns"}
        set worst [expr {min($ns,$worst)}]
        lappend seen $end
        incr total
        puts $f "$initial\t$ns\t$launch\t$capture\t$src\t$end"
    }
    if {[lsort $ends] ne [lsort $seen]} {error "Incomplete $src [llength $seen] of [llength $ends]"}
    puts "TIMING16_RECHECK $src count=[llength $ends] worst=$worst"
}
close $f
if {$total!=[regexp -all -line {^TIMING-16#[0-9]+ Warning} $data]} {error "Unhandled warnings"}
puts "TIMING16_RECHECK_COMPLETE $total"
