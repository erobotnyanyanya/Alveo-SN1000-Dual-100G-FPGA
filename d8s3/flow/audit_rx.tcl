# Report only. Run in-memory after post_route with the S3 netlist open.
# Do not touch clocks, timing constraints, design or placement.
proc s3_audit_rx {} {
    set fd [open s3_rx_paths.txt w]
    try {
        set ds [get_cells -quiet -hier -filter {NAME =~ */packet/dest_hsdata_ff_reg*}]
        set ss [get_cells -quiet -hier -filter {NAME =~ */packet/src_hsdata_ff_reg*}]
        puts $fd "handshake src=[llength $ss] dest=[llength $ds]"
        if {[llength $ds] && [llength $ss]} {
            report_timing -from $ss -to $ds -delay_type max -max_paths 5 -file s3_packet.rpt
            set paths [get_timing_paths -quiet -from $ss -to $ds -delay_type max -max_paths 512 -nworst 1]
            foreach path $paths {
                puts $fd "path [get_property STARTPOINT_PIN $path] [get_property ENDPOINT_PIN $path] [get_property REQUIREMENT $path] [get_property SLACK $path]"
            }
        }
        foreach cell [get_cells -quiet -hier -filter {NAME =~ *experiment/pulse_reg* && IS_SEQUENTIAL}] {
            set q [get_pins -quiet -of_objects $cell -filter {REF_PIN_NAME == Q}]
            if {![llength $q]} {continue}
            puts $fd "pulse $q"
            foreach end [all_fanout -quiet -flat -endpoints_only -from $q] {
                puts $fd "load $end"
            }
        }
        foreach pin [get_pins -quiet -hier -filter {NAME =~ */cmac_inst/gtwiz_reset_rx_datapath* || NAME =~ */cmac_inst/gtwiz_reset_tx_datapath*}] {
            puts $fd "reset $pin [get_nets -quiet -of_objects $pin] [all_fanin -quiet -flat -startpoints_only -to $pin]"
        }
    } finally { close $fd }
}
s3_audit_rx
