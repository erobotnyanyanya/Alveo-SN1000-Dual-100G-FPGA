# Source this file in Vivado Hardware Manager, with the intended XCU26 selected.
# Only local probe metadata is set. No programming, resets or writes to the card.
namespace eval ::d8s3 {
    variable busy
    if {![info exists busy]} {set busy 0}
}
proc ::d8s3::record {line} {
    variable log
    puts $log $line
    flush $log
    if {![string match "S3_MON *" $line]} {puts $line}
}
proc ::d8s3::guard_s3 {d tag} {
    if {$tag in {START END}} {
        refresh_hw_device -update_hw_probes false $d
        set code [string tolower [get_property REGISTER.USERCODE $d]]
        if {$code ne "0x44385333" || [get_property REGISTER.IR.BIT5_DONE $d]!=1 ||
                ([get_property REGISTER.CONFIG_STATUS $d]&0x6011)!=0x6010 ||
                ([get_property REGISTER.BOOT_STATUS $d]&0xff)!=1} {error "Wrong image or configuration"}
    }
    set mon [get_hw_sysmons -quiet -of_objects $d]
    if {[llength $mon]!=1} {error "Expected one SysMon"}
    refresh_hw_sysmon -properties {VCCINT VCCBRAM VCCAUX TEMPERATURE} $mon
    foreach {prop lo hi} {VCCINT 0.825 0.876 VCCBRAM 0.8 0.9 VCCAUX 1.7 1.9 TEMPERATURE 0 70} {
        set v [get_property $prop $mon]
        if {![string is double -strict $v] || !($v>=$lo && $v<=$hi)} {error "Unexpected $prop = $v"}
    }
}
proc ::d8s3::get_words_s3 {a addr n} {
    if {$addr != 0 || $n ni {10 14 48}} {error "Read out of range"}
    set t [create_hw_axi_txn s3_[clock clicks] $a -address [format %08X $addr] -type read -len $n]
    try {
        run_hw_axi $t
        if {[get_property STATUS.RRESP $a] ne "OKAY"} {error "AXI read failed"}
        set raw [string tolower [get_property DATA $t]]
        regsub -all {0x|[[:space:]_]} $raw {} raw
        if {[string length $raw]!=8*$n || ![regexp {^[0-9a-f]+$} $raw]} {error "AXI short read"}
        return [regexp -all -inline {[0-9a-f]{8}} $raw]
    } finally {delete_hw_axi_txn $t}
}
proc ::d8s3::head_s3 {a n} {
    set h [get_words_s3 $a 0 $n]
    set rev [expr {[lindex $h end] in {4e364438 47505232} && [lindex $h end-7] eq "abcdfed0"}]
    if {$rev} {set h [lreverse $h]}
    if {[lindex $h 7] ne "abcdfed0" || [lindex $h 0] ni {4e364438 47505232}} {error "Bad AXI magic"}
    return [list $h $rev]
}
proc ::d8s3::board_header_s3 {a n} {
    lassign [head_s3 $a $n] h rev
    if {[lrange $h 0 1] ne {4e364438 12150130} || ![regexp {^4438530[0-3]$} [lindex $h 2]] ||
        [lrange $h 3 6] ne {00000000 00000000 00000000 00000000}} {error "Unexpected control state $h"}
    return $h
}
proc ::d8s3::board_s3 {a} {
    set h [board_header_s3 $a 10]
    record "S3_BOARD ms=[clock milliseconds] state=[lindex $h 2] mac0=[scan [lindex $h 8] %llx] mac1=[scan [lindex $h 9] %llx]"
}
proc ::d8s3::save_s3 {dest lines} {
    variable folder
    set f [open [file join $folder $dest] {WRONLY CREAT EXCL}]
    try {puts $f [join $lines "\n"]} finally {close $f}
}
# Only the last two clock-frequency words of the legacy header are live
# estimates. Compare every other word between the two terminal reads.
proc ::d8s3::read_trial_s3 {a} {
    set h [board_header_s3 $a 48]
    if {[lindex $h 10] ne "44385333" || [lindex $h 15] ne "abcdfed0" ||
        [scan [lindex $h 13] %llx]!=60000 || [scan [lindex $h 14] %llx]!=2000 ||
        ![regexp {^53[0-9a-f]{6}$} [lindex $h 11]]} {error "Bad S3 trial header"}
    return $h
}
proc ::d8s3::trial_s3 {a d} {
    set started [clock milliseconds]
    # At power-on allow 120s for modules, 2x15s to lock, 2x60s samples,
    # and 10s for reset acknowledgement, poll granularity and JTAG latency.
    set deadline [expr {$started+280000}]
    set health [expr {$started+10000}]
    while {1} {
        set h [read_trial_s3 $a]
        set status [scan [lindex $h 11] %llx]
        set phase [expr {$status & 15}]
        set now [clock milliseconds]
        record "S3_WAIT ms=[expr {$now-$started}] phase=$phase status=[lindex $h 11] state=[lindex $h 2] samples=[expr {($status>>12)&15}] relock_ms=[scan [lindex $h 12] %llx]"
        flush stdout
        if {$phase>11} {error "Invalid S3 phase"}
        if {$phase>=10 || $now>=$deadline} {break}
        if {$now>=$health} {
            guard_s3 $d WAIT
            set health [expr {$now+10000}]
        }
        after [expr {max(0,min(2000,$deadline-[clock milliseconds]))}]
    }
    save_s3 trial.hex $h
    after 200
    set second [read_trial_s3 $a]
    save_s3 trial_confirm.hex $second
    set stable [expr {$phase>=10 && [lreplace $h 8 9] eq [lreplace $second 8 9]}]
    record "S3_TERMINAL phase=$phase stable=$stable status=[lindex $h 11] confirmed=[lindex $second 11]"
    # A completed hardware sequence still requires offline counter checks.
    return [expr {$stable && $phase==10}]
}
proc ::d8s3::inputs_s3 {v port mask} {
    set covered 0
    set result 0
    foreach p [get_hw_probes -quiet -of_objects $v -filter "TYPE == vio_input && PROBE_PORT == $port"] {
        set value [get_property INPUT_VALUE $p]
        if {![regexp -nocase {^(?:0x)?([0-9a-f]+)$} $value -> digits]} {continue}
        set lo [get_property PROBE_PORT_BITS $p]
        set width [get_property PROBE_PORT_BIT_COUNT $p]
        set result [expr {$result | ([expr 0x$digits] << $lo)}]
        set covered [expr {$covered | (((1<<$width)-1)<<$lo)}]
    }
    if {($covered & $mask)!=$mask} {error "Bad CMAC data port $port"}
    return $result
}
proc ::d8s3::observe_s3 {d ltx seconds_s3} {
    guard_s3 $d START
    set_property PROBES.FILE $ltx $d
    set_property FULL_PROBES.FILE $ltx $d
    refresh_hw_device $d
    set axes [get_hw_axis -quiet -of_objects $d]
    if {[llength $axes]!=2} {error "Wrong AXI count"}
    foreach a $axes {
        lassign [head_s3 $a 10] h rev
        if {[lindex $h 0] eq "4e364438"} {set board $a} else {set gpr $a}
    }
    if {![info exists board] || ![info exists gpr]} {error "Not D8S3"}
    board_s3 $board
    set finished [trial_s3 $board $d]
    # Read only the management status header, never the UART trace RAM.
    lassign [head_s3 $gpr 14] g reverse
    if {[lindex $g 0] ne "47505232"} {error "Missing GPR2"}
    record "S3_GPR detail=[lindex $g 5] pins=[lindex $g 8] errors=[lindex $g 4]"
    guard_s3 $d OBSERVE
    if {!$finished || $seconds_s3==0} {guard_s3 $d END; return $finished}
    set all [get_hw_vios -quiet -of_objects $d]
    if {[llength $all]!=5} {error "Wrong VIO count"}
    foreach p {0 1} {
        set v {}
        foreach obj $all {
            if {[string match "*port_debug?$p?*status_vio" [get_property INSTANCE_NAME $obj]]} {lappend v $obj}
        }
        if {[llength $v]!=1 || [llength [get_hw_probes -quiet -of_objects $v -filter {TYPE == vio_output}]]} {
            error "Unexpected VIO"
        }
        set vio($p) $v
    }
    after 3000
    set started [clock milliseconds]
    record "S3_MON_SECONDS $seconds_s3"
    for {set i 0} {$i<=$seconds_s3} {incr i} {
        set delay [expr {$started+1000*$i-[clock milliseconds]}]
        if {$delay>0} {after $delay}
        if {$i%10==0} {board_s3 $board}
        foreach p {0 1} {
            set v $vio($p)
            refresh_hw_vio $v
            set s [inputs_s3 $v 0 [expr {0xf7ff|(((1<<48)-1)<<32)}]]
            set r [inputs_s3 $v 1 [expr {((1<<128)-1)<<128}]]
            set f [inputs_s3 $v 2 [expr {(1<<192)-1}]]
            if {($f>>184)!=0xf5} {error "Wrong FEC signature"}
            set fields {}
            foreach val [list $s $r $f] {
                # Tcl's integer format truncates wide vectors on some platforms.
                for {set j 0} {$j<8} {incr j} {
                    lappend fields [format %08x [expr {($val>>(32*$j))&0xffffffff}]]
                }
            }
            record "S3_MON i=$i p=$p ms=[clock milliseconds] words=[join $fields ,]"
        }
        flush stdout
        if {$i%15==14} {guard_s3 $d WATCH}
    }
    guard_s3 $d END
    return $finished
}

# seconds selects additional live monitoring, not the autonomous trial duration.
proc ::d8s3::readback {ltx output {seconds 0}} {
    variable busy
    variable folder
    variable log
    if {$busy} {error "Capture already in progress"}
    if {$seconds ni {0 60 300}} {error "Expected 0, 60 or 300 seconds"}
    set ltx [file normalize $ltx]
    if {![file isfile $ltx] || [file extension $ltx] ne ".ltx"} {error "Missing D8S3 LTX"}
    set d [current_hw_device]
    if {[llength $d]!=1 || ![string match -nocase "xcu26*" $d]} {error "Select one XCU26"}
    set folder [file normalize $output]
    if {[file exists $folder]} {error "Use a new output directory"}
    file mkdir $folder
    set log [open [file join $folder observe.log] {WRONLY CREAT EXCL}]
    set busy 1
    try {
        record "S3_CAPTURE seconds=$seconds"
        set ok [observe_s3 $d $ltx $seconds]
        record "S3_OBSERVATION_COMPLETE trial=$ok"
        if {!$ok} {error "Trial failed or incomplete; inspect phase and snapshots"}
    } finally {
        set busy 0
        close $log
    }
}
