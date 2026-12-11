package require -exact sopc 11.0

set_module_property NAME speech_preprocess_avalon
set_module_property DISPLAY_NAME "Speech Preprocessing Avalon-MM"
set_module_property VERSION 1.1
set_module_property GROUP "Speech Processing"
set_module_property TOP_LEVEL_HDL_FILE speech_preprocess_avalon.sv
set_module_property TOP_LEVEL_HDL_MODULE speech_preprocess_avalon
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE false

foreach {name kind} {synth QUARTUS_SYNTH sim_verilog SIM_VERILOG sim_vhdl SIM_VHDL} {
    add_fileset $name $kind emit_sources
    set_fileset_property $name TOP_LEVEL speech_preprocess_avalon
}

set source_root [file dirname [info script]]
proc emit_sources {name} {
    global source_root
    set qsf [open [file join $source_root speech_preprocess_avalon.qsf] r]
    set lines [split [read $qsf] \n]
    close $qsf
    foreach line $lines {
        if {[string compare [lrange $line 0 2] {set_global_assignment -name SYSTEMVERILOG_FILE}] != 0} { continue }
        set file [lindex $line 3]
        if {[string compare $file speech_preprocess.sv] == 0} {
            set core [open [file join $source_root $file] r]
            set text [read $core]
            close $core
            add_fileset_file $file SYSTEM_VERILOG TEXT "`define SPEECH_REGISTER_BRIDGE\n$text\n`undef SPEECH_REGISTER_BRIDGE\n"
        } else {
            add_fileset_file $file SYSTEM_VERILOG PATH $file
        }
    }
    foreach file {window/window_rom.mem window/window_phase_step.mem fft/fft_twiddles.mem mel/mel_coefficients.mem logarithm/log2_fraction.mem} {
        add_fileset_file $file OTHER PATH $file
    }
}

add_interface clock clock end
add_interface_port clock i_clk clk Input 1
add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
add_interface_port reset i_srst_n reset_n Input 1

add_interface slave avalon end
set_interface_property slave associatedClock clock
set_interface_property slave associatedReset reset
set_interface_property slave addressUnits WORDS
set_interface_property slave maximumPendingReadTransactions 1
set_interface_property slave readLatency 0
set_interface_property slave readWaitTime 0
set_interface_property slave writeWaitTime 0
add_interface_port slave i_avs_address address Input 6
add_interface_port slave i_avs_read read Input 1
add_interface_port slave i_avs_write write Input 1
add_interface_port slave i_avs_writedata writedata Input 32
add_interface_port slave i_avs_byteenable byteenable Input 4
add_interface_port slave o_avs_waitrequest waitrequest Output 1
add_interface_port slave o_avs_readdata readdata Output 32
add_interface_port slave o_avs_readdatavalid readdatavalid Output 1

add_interface interrupt interrupt sender
set_interface_property interrupt associatedAddressablePoint slave
set_interface_property interrupt associatedClock clock
set_interface_property interrupt associatedReset reset
add_interface_port interrupt o_irq irq Output 1
