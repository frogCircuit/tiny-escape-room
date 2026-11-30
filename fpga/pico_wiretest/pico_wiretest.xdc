# pins from ../basys3/basys3.xdc (Digilent master XDC): clock, SW15 (walk), the Pico wiring, the LEDs
set_property -dict { PACKAGE_PIN W5 IOSTANDARD LVCMOS33 } [get_ports {clk}]
set_property -dict { PACKAGE_PIN R2 IOSTANDARD LVCMOS33 } [get_ports {walk}]
set_property -dict { PACKAGE_PIN U16 IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN E19 IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U19 IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN V19 IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_property -dict { PACKAGE_PIN W18 IOSTANDARD LVCMOS33 } [get_ports {led[4]}]
set_property -dict { PACKAGE_PIN U15 IOSTANDARD LVCMOS33 } [get_ports {led[5]}]
set_property -dict { PACKAGE_PIN U14 IOSTANDARD LVCMOS33 } [get_ports {led[6]}]
set_property -dict { PACKAGE_PIN V14 IOSTANDARD LVCMOS33 } [get_ports {led[7]}]
set_property -dict { PACKAGE_PIN V13 IOSTANDARD LVCMOS33 } [get_ports {led[8]}]
set_property -dict { PACKAGE_PIN V3 IOSTANDARD LVCMOS33 } [get_ports {led[9]}]
set_property -dict { PACKAGE_PIN W3 IOSTANDARD LVCMOS33 } [get_ports {led[10]}]
set_property -dict { PACKAGE_PIN U3 IOSTANDARD LVCMOS33 } [get_ports {led[11]}]
set_property -dict { PACKAGE_PIN P3 IOSTANDARD LVCMOS33 } [get_ports {led[12]}]
set_property -dict { PACKAGE_PIN N3 IOSTANDARD LVCMOS33 } [get_ports {led[13]}]
set_property -dict { PACKAGE_PIN P1 IOSTANDARD LVCMOS33 } [get_ports {led[14]}]
set_property -dict { PACKAGE_PIN L1 IOSTANDARD LVCMOS33 } [get_ports {led[15]}]
set_property -dict { PACKAGE_PIN K17 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[0]}]  ;# JC1 ui_in[0]
set_property -dict { PACKAGE_PIN M18 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[1]}]  ;# JC2 ui_in[1]
set_property -dict { PACKAGE_PIN N17 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[2]}]  ;# JC3 ui_in[2]
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[3]}]  ;# JC4 ui_in[3]
set_property -dict { PACKAGE_PIN L17 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[4]}]  ;# JC7 ui_in[4]
set_property -dict { PACKAGE_PIN M19 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[5]}]  ;# JC8 ui_in[5]
set_property -dict { PACKAGE_PIN P17 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[6]}]  ;# JC9 ui_in[6]
set_property -dict { PACKAGE_PIN R18 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_ui[7]}]  ;# JC10 ui_in[7]
set_property -dict { PACKAGE_PIN A14 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_uio[0]}]  ;# JB1 uio[0] submit
set_property -dict { PACKAGE_PIN A16 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_uio[1]}]  ;# JB2 uio[1] serial data
set_property -dict { PACKAGE_PIN B15 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_uio[2]}]  ;# JB3 uio[2] serial clock
set_property -dict { PACKAGE_PIN C16 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports {ext_clk}]  ;# JB10 clk
set_property -dict { PACKAGE_PIN N1 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_rst_n}]  ;# XA4_N rst_n (active low)
set_property -dict { PACKAGE_PIN B16 IOSTANDARD LVCMOS33 } [get_ports {ext_uio_o[0]}]  ;# JB4 uio[3] busy
set_property -dict { PACKAGE_PIN A15 IOSTANDARD LVCMOS33 } [get_ports {ext_uio_o[1]}]  ;# JB7 uio[4] serial out
set_property -dict { PACKAGE_PIN A17 IOSTANDARD LVCMOS33 } [get_ports {ext_uio_o[2]}]  ;# JB8 uio[6] door
set_property -dict { PACKAGE_PIN C15 IOSTANDARD LVCMOS33 } [get_ports {ext_uio_o[3]}]  ;# JB9 uio[7] wrong
set_property -dict { PACKAGE_PIN J3 IOSTANDARD LVCMOS33 } [get_ports {ext_uio_o[4]}]  ;# XA1_P uio[5] buzzer
set_property -dict { PACKAGE_PIN L3 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_xa[0]}]  ;# XA2_P
set_property -dict { PACKAGE_PIN M2 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_xa[1]}]  ;# XA3_P
set_property -dict { PACKAGE_PIN N2 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_xa[2]}]  ;# XA4_P
set_property -dict { PACKAGE_PIN K3 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_xa[3]}]  ;# XA1_N
set_property -dict { PACKAGE_PIN M3 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_xa[4]}]  ;# XA2_N
set_property -dict { PACKAGE_PIN M1 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ext_xa[5]}]  ;# XA3_N
