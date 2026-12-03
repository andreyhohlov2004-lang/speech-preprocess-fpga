if {![file exists work]} { vlib work }
set rtl [glob input_ram/*.sv fir/*.sv frame_buffer/*.sv window/*.sv fft/*.sv spectral_power/*.sv mel/*.sv logarithm/*.sv normalization/*.sv output_fifo/*.sv]
eval vlog -sv $rtl speech_preprocess.sv tests/tb_speech_preprocess.sv
vsim -onfinish stop work.tb_speech_preprocess
run -all
