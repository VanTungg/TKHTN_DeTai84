set root_dir     [file dirname [file dirname [file normalize [info script]]]]
set soc_proj_dir "$root_dir/dtree_soc"
set ip_repo_dir  "$root_dir/ip_repo"
set xdc_file     "$root_dir/constraints/arty_a7_35t.xdc"
set xsa_file     "$soc_proj_dir/design_1_wrapper.xsa"

file delete -force $soc_proj_dir
create_project dtree_soc $soc_proj_dir -part xc7a35ticsg324-1L -force
set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project]
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]

set_property ip_repo_paths $ip_repo_dir [current_project]
update_ip_catalog

create_bd_design "design_1"

create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:* clk_wiz_0
set_property -dict [list \
    CONFIG.CLK_IN1_BOARD_INTERFACE {sys_clock} \
    CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
    CONFIG.RESET_BOARD_INTERFACE {reset} \
    CONFIG.RESET_PORT {resetn} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.USE_BOARD_FLOW {true} \
] [get_bd_cells clk_wiz_0]

apply_bd_automation -rule xilinx.com:bd_rule:board -config { Board_Interface {sys_clock ( System Clock ) } Manual_Source {Auto} } [get_bd_pins clk_wiz_0/clk_in1]
apply_bd_automation -rule xilinx.com:bd_rule:board -config { Board_Interface {reset ( System Reset ) } Manual_Source {Auto} } [get_bd_pins clk_wiz_0/resetn]

create_bd_cell -type ip -vlnv xilinx.com:ip:microblaze:* microblaze_0
apply_bd_automation -rule xilinx.com:bd_rule:microblaze -config { \
    axi_intc {0} \
    axi_periph {Enabled} \
    cache {None} \
    clk {/clk_wiz_0/clk_out1 (100 MHz)} \
    cores {1} \
    debug_module {Debug Only} \
    ecc {None} \
    local_mem {128KB} \
    preset {None} \
} [get_bd_cells microblaze_0]

if {[llength [get_bd_pins -quiet rst_clk_wiz_0_100M/ext_reset_in]] > 0} {
    if {[llength [get_bd_nets -quiet -of_objects [get_bd_pins rst_clk_wiz_0_100M/ext_reset_in]]] == 0} {
        connect_bd_net [get_bd_ports reset] [get_bd_pins rst_clk_wiz_0_100M/ext_reset_in]
    }
}

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_uartlite:* axi_uartlite_0
set_property -dict [list \
    CONFIG.C_BAUDRATE {115200} \
] [get_bd_cells axi_uartlite_0]
create_bd_intf_port -mode Master -vlnv xilinx.com:interface:uart_rtl:1.0 usb_uart
connect_bd_intf_net [get_bd_intf_ports usb_uart] [get_bd_intf_pins axi_uartlite_0/UART]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:* axi_gpio_0
set_property -dict [list \
    CONFIG.C_IS_DUAL {1} \
    CONFIG.C_GPIO_WIDTH {4} \
    CONFIG.C_ALL_INPUTS {1} \
    CONFIG.C_GPIO2_WIDTH {4} \
    CONFIG.C_ALL_INPUTS_2 {1} \
] [get_bd_cells axi_gpio_0]
make_bd_pins_external [get_bd_pins axi_gpio_0/gpio_io_i]
make_bd_pins_external [get_bd_pins axi_gpio_0/gpio2_io_i]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_timer:* axi_timer_0

create_bd_cell -type ip -vlnv xilinx.com:user:dtree_ip:1.0 dtree_ip_0
make_bd_pins_external [get_bd_pins dtree_ip_0/led_out]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} \
    Clk_slave {Auto} \
    Clk_xbar {Auto} \
    Master {/microblaze_0 (Periph)} \
    Slave {/axi_uartlite_0/S_AXI} \
    ddr_seg {Auto} \
    intc_ip {Auto} \
    master_apm {0} \
} [get_bd_intf_pins axi_uartlite_0/S_AXI]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} \
    Clk_slave {Auto} \
    Clk_xbar {Auto} \
    Master {/microblaze_0 (Periph)} \
    Slave {/axi_gpio_0/S_AXI} \
    ddr_seg {Auto} \
    intc_ip {Auto} \
    master_apm {0} \
} [get_bd_intf_pins axi_gpio_0/S_AXI]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} \
    Clk_slave {Auto} \
    Clk_xbar {Auto} \
    Master {/microblaze_0 (Periph)} \
    Slave {/axi_timer_0/S_AXI} \
    ddr_seg {Auto} \
    intc_ip {Auto} \
    master_apm {0} \
} [get_bd_intf_pins axi_timer_0/S_AXI]

apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config { \
    Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} \
    Clk_slave {Auto} \
    Clk_xbar {Auto} \
    Master {/microblaze_0 (Periph)} \
    Slave {/dtree_ip_0/s_axi} \
    ddr_seg {Auto} \
    intc_ip {Auto} \
    master_apm {0} \
} [get_bd_intf_pins dtree_ip_0/s_axi]

validate_bd_design
save_bd_design
generate_target all [get_files "$soc_proj_dir/dtree_soc.srcs/sources_1/bd/design_1/design_1.bd"]
set wrapper_path [make_wrapper -files [get_files "$soc_proj_dir/dtree_soc.srcs/sources_1/bd/design_1/design_1.bd"] -top]
add_files -norecurse $wrapper_path
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1

add_files -fileset constrs_1 -norecurse $xdc_file

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

set status   [get_property STATUS [get_runs impl_1]]
set progress [get_property PROGRESS [get_runs impl_1]]
puts "IMPL_STATUS: $status | PROGRESS: $progress"
if {$progress ne "100%" || [string match "*ERROR*" $status]} {
    error "Implementation/Bitstream failed: $status"
}

open_run impl_1
report_utilization -hierarchical -hierarchical_depth 3 -file "$root_dir/docs/utilization_impl.rpt"
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -max_paths 10 -file "$root_dir/docs/timing_summary.rpt"
close_design

write_hw_platform -fixed -include_bit -force -file $xsa_file
puts "EXPORT_XSA_SUCCESS: $xsa_file"
close_project
