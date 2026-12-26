set root_dir [file dirname [file dirname [file normalize [info script]]]]
set ip_dir   "$root_dir/ip_repo/dtree_ip_1_0"
set tmp_dir  "$root_dir/scripts/_tmp_pkg_dtree"

set hdl_files [list \
    "$ip_dir/hdl/dtree_core.v" \
    "$ip_dir/hdl/dtree_axi_lite.v" \
    "$ip_dir/hdl/dtree_ip.v" \
]

puts "=== [1/2] Running standalone synthesis check for dtree_ip ==="
create_project -in_memory -part xc7a35ticsg324-1L
set_property target_language Verilog [current_project]
read_verilog $hdl_files
synth_design -top dtree_ip -part xc7a35ticsg324-1L
report_utilization -file "$root_dir/docs/dtree_ip_standalone_util.rpt"
close_design
close_project

puts "=== [2/2] Packaging xilinx.com:user:dtree_ip:1.0 ==="
file delete -force $tmp_dir
file delete -force "$ip_dir/component.xml"
file delete -force "$ip_dir/xgui"

create_project _tmp_pkg_dtree $tmp_dir -part xc7a35ticsg324-1L -force
set_property target_language Verilog [current_project]
add_files -norecurse $hdl_files
set_property top dtree_ip [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ip_dir -vendor xilinx.com -library user -taxonomy /UserIP -force
set core [ipx::current_core]

set_property name         {dtree_ip} $core
set_property version      {1.0} $core
set_property display_name {dtree_ip_v1_0 (Topic 84 Decision Tree int8)} $core
set_property description  {15-node depth<=4 int8 Decision Tree hardware inference IP with AXI4-Lite interface} $core
set_property supported_families {artix7 Production artix7 Pre-Production} $core

puts "Inferred bus interfaces: [ipx::get_bus_interfaces -of_objects $core]"

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core

close_project
file delete -force $tmp_dir
puts "PACKAGE_DTREE_IP_SUCCESS"
