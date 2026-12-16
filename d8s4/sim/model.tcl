# Export only into the caller's new simulation directory.
lassign $argv checkpoint output
open_checkpoint $checkpoint
write_verilog -mode funcsim $output
close_design
