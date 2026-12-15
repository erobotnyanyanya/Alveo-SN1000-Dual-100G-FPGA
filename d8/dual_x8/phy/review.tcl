# Read-only, repeatable D8 topology checks in the current linked or routed design.
# No project, device, netlist, constraint, or output file changes.
namespace eval ::d8_phy {
    proc need {condition why} {
        if {!$condition} {error "D8_PHY: $why"}
    }
    proc one {objs what} {
        need [expr {[llength $objs] == 1}] "$what: expected one object, got '$objs'"
        return [lindex $objs 0]
    }
    proc pin {cell name} {
        return [one [get_pins -quiet $cell/$name] "$cell/$name"]
    }
    proc port {base n} {
        set name [format {%s[%d]} $base $n]
        return [one [get_ports -quiet $name] $name]
    }
    proc segments {object} {
        set segs [get_nets -quiet -segments -of_objects $object]
        need [llength $segs] "unconnected $object"
        return $segs
    }
    proc joined {a b} {
        set segs [segments $a]
        foreach n [get_nets -quiet -of_objects $b] {
            if {[lsearch -exact $segs $n] >= 0} {return}
        }
        error "D8_PHY: broken connection $a -> $b"
    }
    proc driver {object} {
        set nets [segments $object]
        return [one [get_pins -quiet -leaf -of_objects $nets -filter {DIRECTION == OUT}] "driver of $object"]
    }
    proc owner {p} {
        return [one [get_cells -quiet -of_objects $p] "owner of $p"]
    }
    proc check_ball {pad ball} {
        set got [get_property PACKAGE_PIN $pad]
        need [expr {$got eq $ball}] "$pad pin '$got', expected $ball"
    }
    proc reset {ep i} {
        set pad [port pcie_rstn [expr {$i==2 ? 1 : 0}]]
        check_ball $pad [expr {$i==2 ? "AJ17" : "AK18"}]
        set d [driver [pin $ep sys_rst_n]]
        set buf [owner $d]
        set ref [get_property REF_NAME $buf]
        need [expr {$ref in {IBUF IBUFCTRL}}] "$ep reset source is $ref"
        set input [pin $buf I]
        if {$ref eq "IBUFCTRL"} {
            set ib [owner [driver $input]]
            need [expr {[get_property REF_NAME $ib] eq "INBUF"}] "$ep missing INBUF"
            set input [pin $ib PAD]
        }
        joined $pad $input
        puts "D8_PERST $ep $pad -> $d"
        return $d
    }
    proc reference {ep i} {
        set gt [driver [pin $ep sys_clk_gt]]
        set div [driver [pin $ep sys_clk]]
        set buf [owner $gt]
        need [expr {[get_property REF_NAME $buf] eq "IBUFDS_GTE4" &&
                    $gt eq [pin $buf O] && $div eq [pin $buf ODIV2]}] "$ep REFCLK $gt $div"
        foreach pol {p n} pin {I IB} ball [lindex {{AF8 AF7} {AL10 AL9} {AC10 AC9}} $i] {
            set pad [port pcie_refclk_$pol $i]
            check_ball $pad $ball
            joined $pad [pin $buf $pin]
        }
        puts "D8_REFCLK $ep <- $buf pair=$i"
        return $buf
    }
    proc lanes {ep i} {
        set seen {}
        set located 0
        for {set n 0} {$n < 8} {incr n} {
            set lane [expr {8*$i+$n}]
            set ch [expr {$i == 2 ? $lane : 15-$lane}]
            set site GTYE4_CHANNEL_X0Y$ch
            set gts {}
            foreach suffix {rxp rxn txp txn} {
                set pad [port pcie_$suffix $lane]
                joined $pad [pin $ep [format {pci_exp_%s[%d]} $suffix $n]]
                set leaf [one [get_pins -quiet -leaf -of_objects [segments $pad]] "$pad GT terminal"]
                set terminal GTY[string toupper $suffix]
                need [expr {[get_property REF_PIN_NAME $leaf] eq $terminal}] "$pad goes to $leaf"
                set gt [owner $leaf]
                need [expr {[get_property REF_NAME $gt] eq "GTYE4_CHANNEL"}] "$pad is not GTY"
                lappend gts $gt
                set ball [get_property PACKAGE_PIN $pad]
                if {$ball ne ""} {
                    set loc [get_sites -quiet -of_objects [get_package_pins -quiet $ball]]
                    need [expr {$loc eq $site}] "$pad on $ball at $loc, expected $site"
                } elseif {$i!=2 || [string index $suffix end] ne "n"} {
                    error "D8_PHY: missing PACKAGE_PIN on $pad"
                }
            }
            set gt [one [lsort -unique $gts] "GT for $ep lane $n"]
            need [expr {[lsearch -exact $seen $gt] < 0}] "$ep duplicate GT $gt"
            lappend seen $gt
            set loc [get_property LOC $gt]
            if {$loc ne ""} {
                need [expr {$loc eq $site}] "$gt placed at $loc, expected $site"
                incr located
            }
        }
        need [expr {$located == 8}] "$ep: only $located GTY LOCs resolved by child XDC and package pins"
        puts "D8_LANES $ep 32/32 terminals, 8 distinct GTYs, $located assigned LOCs"
        return $seen
    }
    proc decode {raw} {
        # Vivado reports Verilog bit vectors, e.g. 5'h08 and 4'b1000.
        if {[regexp -nocase {^[0-9]+'([bdh])([[:xdigit:]]+)$} $raw _ base digits]} {
            switch [string tolower $base] {
                h {scan $digits %x value}
                d {scan $digits %d value}
                b {set value 0; foreach bit [split $digits ""] {set value [expr {2*$value+$bit}]}}
            }
        } elseif {[regexp -nocase {^0x[[:xdigit:]]+$} $raw]} {
            scan $raw %x value
        } elseif {[regexp {^[0-9]+$} $raw]} {
            scan $raw %d value
        } else {
            error "D8_PHY: unexpected numeric property '$raw'"
        }
        return $value
    }
    proc hard_id {hard signal} {
        # Device and vendor IDs are hard-block INPUTS. A dynamic signal has no
        # statically provable value, and is reported as such rather than guessed.
        set value 0
        for {set i 0} {$i < 16} {incr i} {
            set p [pin $hard [format {%s[%d]} $signal $i]]
            set nets [get_nets -quiet -of_objects $p]
            if {[llength $nets]!=1} {return dynamic}
            switch [get_property TYPE $nets] {
                POWER {set value [expr {$value | (1<<$i)}]}
                GROUND {}
                default {return dynamic}
            }
        }
        return [format %04X $value]
    }
    proc capabilities {ep i hardblocks} {
        set hard {}
        foreach block $hardblocks {
            if {[string first "$ep/" $block]==0} {lappend hard $block}
        }
        set hard [one $hard "PCIE4CE4 below $ep"]
        set target PCIE4CE4_X0Y[lindex {1 0 2} $i]
        set site [get_property LOC $hard]
        need [expr {$site eq $target}] "$ep HIP $site, expected $target"
        set expected [list PL_LINK_CAP_MAX_LINK_SPEED 8 PL_LINK_CAP_MAX_LINK_WIDTH 8 \
                         TL_PF_ENABLE_REG [expr {int($i==2)}] \
                         PF0_BAR2_APERTURE_SIZE 17 PF0_BAR2_CONTROL 6]
        if {$i<2} {
            lappend expected PF0_CLASS_CODE 0x028000 PF0_BAR0_APERTURE_SIZE 11 \
                             PF0_BAR0_CONTROL 6 PF0_MSIX_CAP_TABLE_SIZE 9 SRIOV_CAP_ENABLE 0
        }
        foreach {key want} $expected {
            set got [get_property $key $hard]
            need [expr {[decode $got] == $want}] "$ep $key=$got, expected $want"
        }
        set vid [hard_id $hard CFGVENDID]
        set did [hard_id $hard CFGDEVIDPF0]
        need [expr {$vid in {10EE dynamic} && $did in {9048 dynamic}}] "$ep VID:DID=$vid:$did"
        puts "D8_PCIE $ep $site Gen4-x8 PFs=[expr {1+($i==2)}] BAR2=16MiB PF0=$vid:$did"
    }
    proc period {p expected} {
        set clocks [get_clocks -quiet -of_objects $p]
        if {![llength $clocks]} {
            # link_design -ignore_timing can only run the structural checks.
            need [expr {![llength [get_clocks -quiet pcie_refclk]]}] "no clock propagated to $p"
            puts "D8_PHY_NO_TIMING $p"
            return
        }
        set periods [get_property PERIOD $clocks]
        foreach actual $periods {
            if {abs($actual-$expected) < 0.01} {return}
        }
        error "D8_PHY: $p periods=$periods, expected $expected ns"
    }
    proc release {rst clk} {
        # All three D8 host synchronizers release from a local XPM FF.
        set last [owner [driver $rst]]
        set ref [get_property REF_NAME $last]
        need [string match FD* $ref] "$rst does not release directly from a flip-flop ($last)"
        joined $clk [pin $last C]
        puts "D8_RESET $rst from $last ASYNC_REG=[get_property ASYNC_REG $last]"
        return $last
    }
    proc bridge {ep i} {
        # The generated lower/upper scopes may be folded into the instance name.
        # Find the closest enclosing QDMA wrapper by its clock converter.
        set path $ep
        set cdc {}
        while {[set cut [string last / $path]] > 0} {
            set path [string range $path 0 [expr {$cut-1}]]
            set cdc [get_cells -quiet $path/axi_cdc_inst]
            if {[llength $cdc]} {break}
        }
        set cdc [one $cdc "$ep AXI-Lite converter"]
        set s [pin $cdc s_axi_aclk]
        set m [pin $cdc m_axi_aclk]
        set sr [pin $cdc s_axi_aresetn]
        set mr [pin $cdc m_axi_aresetn]
        joined [pin $ep axi_aclk] $s
        period $s 4.0
        period $m 8.0
        release $mr $m
        if {$i < 2} {
            set div [owner [driver $m]]
            need [expr {[get_property REF_NAME $div] eq "BUFGCE_DIV"}] "$ep AXI-Lite divider $div"
            need [expr {[decode [get_property BUFGCE_DIVIDE $div]] == 2}] "$ep divider is not /2"
            joined $s [pin $div I]
            set clear_ff [release [pin $div CLR] $s]
            set bridge_ff [release $sr $s]
            need [expr {$clear_ff ne $bridge_ff}] "$ep shares divider clear and bridge reset"
        } else {
            set div [one [get_cells -quiet $path/clk_div_inst] "$ep Arm clock divider"]
            joined $s [pin $div clk_in1]
            joined $m [pin $div clk_out1]
            joined [pin $ep axi_aresetn] $sr
        }
        puts "D8_CLOCKS $ep divider=$div 250MHz -> 125MHz"
        return [driver $s]
    }
    proc run {} {
        set blocks [get_cells -quiet -hier -filter {REF_NAME == PCIE4CE4}]
        need [expr {[llength $blocks] == 3}] "expected three PCIe hard blocks, found $blocks"
        set gts {}
        set clkbufs {}
        set resets {}
        set sources {}
        foreach i {0 1 2} ref {d8_host0 d8_host1 qdma_no_sriov_1} {
            set ep [one [get_cells -quiet -hier -filter "REF_NAME == $ref || ORIG_REF_NAME == $ref"] $ref]
            set top [lindex {{cmac_port[0].ep} {cmac_port[1].ep} arm_inst} $i]
            need [expr {[string first $top $ep] >= 0}] "$ref outside $top: $ep"
            capabilities $ep $i $blocks
            lappend gts {*}[lanes $ep $i]
            lappend resets [reset $ep $i]
            lappend clkbufs [reference $ep $i]
            period [pin $ep sys_clk_gt] 10.0
            period [pin $ep sys_clk] 10.0
            lappend sources [bridge $ep $i]
        }
        need [expr {[llength [lsort -unique $gts]]==24}] "shared GT channel"
        need [expr {[llength [lsort -unique $clkbufs]]==3}] "shared PCIe REFCLK buffer"
        need [expr {[llength [lsort -unique $sources]]==3}] "shared QDMA user clock source"
        need [expr {[lindex $resets 0] eq [lindex $resets 1] && [lindex $resets 1] ne [lindex $resets 2]}] \
            "incorrect shared slot / dedicated Arm PERST# routing"
        puts "D8_PHY_PASS host0 + host1 + Arm. Static capabilities only. Actual BDF and negotiated links require a host."
    }
}
# Run D8 review
::d8_phy::run
namespace delete ::d8_phy

