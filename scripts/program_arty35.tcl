set root_dir [file dirname [file dirname [file normalize [info script]]]]
set bit_file "$root_dir/dtree_soc/dtree_soc.runs/impl_1/design_1_wrapper.bit"
set elf_file "$root_dir/vitis_ws/dtree_app/build/dtree_app.elf"

if {![file exists $bit_file]} {
    puts "ERROR: Bitstream not found: $bit_file"
    exit 1
}
if {![file exists $elf_file]} {
    puts "ERROR: Firmware ELF not found: $elf_file"
    exit 1
}

puts "=== Connecting to hw_server ==="
connect

set fpga_targets [targets -nocase -filter {name =~ "*xc7a35t*"}]
if {[string trim $fpga_targets] eq ""} {
    puts "ERROR: Khong tim thay board Arty A7-35T (xc7a35t) qua JTAG!"
    puts "Hay kiem tra cap Micro-USB, nguon board va driver Digilent."
    disconnect
    exit 2
}

puts "=== Programming Arty A7-35T Bitstream: $bit_file ==="
targets -set -nocase -filter {name =~ "*xc7a35t*"}
fpga -file $bit_file
after 800

puts "=== Resetting MicroBlaze #0 ==="
targets -set -nocase -filter {name =~ "*MicroBlaze #0*"}
rst -processor
after 200

puts "=== Downloading dtree_app.elf into BRAM ==="
dow $elf_file
after 100

puts "=== Starting MicroBlaze CPU ==="
con
puts "=== DONE! Open UART 115200 8N1 (or run python\\serial_demo.py --port COMx) ==="

disconnect
exit 0
