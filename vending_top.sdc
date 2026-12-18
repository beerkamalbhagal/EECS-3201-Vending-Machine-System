create_clock -name clk_50 -period 20.000 [get_ports {MAX10_CLK1_50}]
derive_clock_uncertainty

# Board switches and buttons are asynchronous and enter synchronizer registers.
set_false_path -from [get_ports {SW[*] KEY[*]}]

# The LEDs and displays are human-facing outputs without an external clock.
set_false_path -to [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
