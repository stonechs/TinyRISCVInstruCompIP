create_clock -name i_clk -period 37.037 [get_ports {i_clk}]
create_generated_clock -name sys_clk -source [get_ports {i_clk}] -master_clock i_clk -multiply_by 1 [get_pins {pll_inst/CLKOUT}]
