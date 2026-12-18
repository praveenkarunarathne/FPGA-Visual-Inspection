# Bind nexys_top ports to the physical Nexys A7 pins and tell Vivado the clock timing.
# PACKAGE_PIN selects a package ball; IOSTANDARD LVCMOS33 configures 3.3 V CMOS signaling.
# get_ports selects the named top-level port, and set_property applies the listed properties.
# Pin assignments let the implemented design communicate with the exact board peripherals.
# The electrical standard tells Vivado the signaling requirements for each digital I/O.
## nexys_a7_box.xdc - pins for nexys_top.v on the Nexys A7-100T
## (copied from Digilent's official Nexys-A7-100T-Master.xdc, only the pins we use)

## 100 MHz clock
# E3 receives the board's 100 MHz oscillator signal.
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { CLK100MHZ }];
# Describe a 10 ns period (1 / 100 MHz), rising at 0 ns and falling at 5 ns. Timing analysis uses this 50% duty-cycle clock.
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { CLK100MHZ }];

## CPU reset (active low)
# C12 connects the active-low CPU reset button; pressing it drives CPU_RESETN low.
set_property -dict { PACKAGE_PIN C12   IOSTANDARD LVCMOS33 } [get_ports { CPU_RESETN }];

## USB-UART  (names are from the PC's point of view in Digilent's file)
# C4 carries serial data from the PC's USB-UART transmitter into the FPGA receiver.
set_property -dict { PACKAGE_PIN C4    IOSTANDARD LVCMOS33 } [get_ports { UART_TXD_IN }];
# D4 carries the FPGA's serial reply to the USB-UART receiver and back to the PC.
set_property -dict { PACKAGE_PIN D4    IOSTANDARD LVCMOS33 } [get_ports { UART_RXD_OUT }];

## LEDs
# H17 drives LD0, illuminated for a valid PASS result.
set_property -dict { PACKAGE_PIN H17   IOSTANDARD LVCMOS33 } [get_ports { LED[0] }];
# K15 drives LD1, illuminated for a valid FAIL result.
set_property -dict { PACKAGE_PIN K15   IOSTANDARD LVCMOS33 } [get_ports { LED[1] }];

## 7-segment display (active low)
# T10 drives cathode a, the top horizontal segment; driving low lights it on an enabled digit.
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { CA }];
# R10 drives cathode b, the upper-right vertical segment.
set_property -dict { PACKAGE_PIN R10   IOSTANDARD LVCMOS33 } [get_ports { CB }];
# K16 drives cathode c, the lower-right vertical segment.
set_property -dict { PACKAGE_PIN K16   IOSTANDARD LVCMOS33 } [get_ports { CC }];
# K13 drives cathode d, the bottom horizontal segment.
set_property -dict { PACKAGE_PIN K13   IOSTANDARD LVCMOS33 } [get_ports { CD }];
# P15 drives cathode e, the lower-left vertical segment.
set_property -dict { PACKAGE_PIN P15   IOSTANDARD LVCMOS33 } [get_ports { CE }];
# T11 drives cathode f, the upper-left vertical segment.
set_property -dict { PACKAGE_PIN T11   IOSTANDARD LVCMOS33 } [get_ports { CF }];
# L18 drives cathode g, the middle horizontal segment.
set_property -dict { PACKAGE_PIN L18   IOSTANDARD LVCMOS33 } [get_ports { CG }];
# H15 drives the decimal point, held high (off) by nexys_top.
set_property -dict { PACKAGE_PIN H15   IOSTANDARD LVCMOS33 } [get_ports { DP }];
# J17 enables the rightmost digit (AN[0]) when low.
set_property -dict { PACKAGE_PIN J17   IOSTANDARD LVCMOS33 } [get_ports { AN[0] }];
# J18 enables the second digit from the right (AN[1]).
set_property -dict { PACKAGE_PIN J18   IOSTANDARD LVCMOS33 } [get_ports { AN[1] }];
# T9 enables the third digit from the right (AN[2]).
set_property -dict { PACKAGE_PIN T9    IOSTANDARD LVCMOS33 } [get_ports { AN[2] }];
# J14 enables the fourth digit from the right (AN[3]).
set_property -dict { PACKAGE_PIN J14   IOSTANDARD LVCMOS33 } [get_ports { AN[3] }];
# P14 connects AN[4], the fifth digit from the right; the driver keeps it disabled.
set_property -dict { PACKAGE_PIN P14   IOSTANDARD LVCMOS33 } [get_ports { AN[4] }];
# T14 connects AN[5], the sixth digit from the right; unused and held high.
set_property -dict { PACKAGE_PIN T14   IOSTANDARD LVCMOS33 } [get_ports { AN[5] }];
# K2 connects AN[6], the seventh digit from the right; unused and held high.
set_property -dict { PACKAGE_PIN K2    IOSTANDARD LVCMOS33 } [get_ports { AN[6] }];
# U13 connects AN[7], the leftmost digit; unused and held high.
set_property -dict { PACKAGE_PIN U13   IOSTANDARD LVCMOS33 } [get_ports { AN[7] }];

# Describe the board's 3.3 V FPGA configuration-bank supply for Vivado electrical checks.
set_property CONFIG_VOLTAGE 3.3 [current_design]
# Specify that the configuration bank selects its voltage through VCCO.
set_property CFGBVS VCCO [current_design]
