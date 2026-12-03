if {![file exists work]} { vlib work }
set project [open speech_preprocess_avalon.qsf r]
set sources {}
foreach line [split [read $project] \n] {
    if {[regexp {^set_global_assignment -name SYSTEMVERILOG_FILE (\S+)\s*$} $line match file]} {
        lappend sources $file
    }
}
close $project
eval vlog -sv +define+SPEECH_REGISTER_BRIDGE $sources tests/tb_speech_registers.sv
vsim -onfinish stop work.tb_speech_registers
run -all
