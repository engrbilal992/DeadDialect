# Build the DeadDialect ZCU102 design: project, block design, bitstream, XSA.
#   vivado -mode batch -source fpga/vivado/build.tcl -tclargs <build_dir>
# Run from the repository root. Outputs <build_dir>/dd_zcu102.bit and .xsa.
#
# Address map (PS view):
#   0xA0000000  64 KiB  program RAM (AXI BRAM controller, port A; core on port B)
#   0xA0010000   4 KiB  dd_ctrl_axil: control, status and keyring tables
set root  [file normalize [file dirname [info script]]/../..]
set build [file normalize [lindex $argv 0]]
if {$build eq ""} { set build $root/fpga/build }
set part xczu9eg-ffvb1156-2-e

create_project dd_zcu102 $build/proj -part $part -force
add_files -norecurse [list \
  $root/fpga/third_party/picorv32/picorv32.v \
  $root/fpga/rtl/dd_remap.sv \
  $root/fpga/rtl/dd_fp_guard.sv \
  $root/fpga/rtl/dd_ctrl_axil.sv \
  $root/fpga/rtl/dd_picorv32_soc.sv \
  $root/fpga/rtl/dd_zcu102_top.sv]
add_files -fileset constrs_1 -norecurse $root/fpga/vivado/dd_zcu102.xdc

# ---------------------------------------------------------------- block design
create_bd_design dd_bd
set zynq_ultra_ps_e_0 [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 zynq_ultra_ps_e_0]
source $root/fpga/vivado/ps_zcu102.tcl

set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_pl]
set smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc]
set_property -dict [list CONFIG.NUM_SI {2} CONFIG.NUM_MI {2}] $smc
set bctl [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_bram_ctrl:4.1 axi_bram_ctrl_0]
set_property -dict [list CONFIG.SINGLE_PORT_BRAM {1} CONFIG.DATA_WIDTH {32} \
  CONFIG.PROTOCOL {AXI4}] $bctl
set bram [create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 blk_mem_gen_0]
set_property -dict [list CONFIG.Memory_Type {True_Dual_Port_RAM} \
  CONFIG.use_bram_block {BRAM_Controller} CONFIG.Enable_32bit_Address {true}] $bram

# External ports: core side of the RAM, AXI-Lite to dd_ctrl_axil, clock, reset
set portb [create_bd_intf_port -mode Slave -vlnv xilinx.com:interface:bram_rtl:1.0 BRAM_PORTB]
set_property -dict [list CONFIG.MASTER_TYPE {BRAM_CTRL} CONFIG.MEM_SIZE {65536} \
  CONFIG.MEM_WIDTH {32} CONFIG.READ_WRITE_MODE {READ_WRITE} CONFIG.MEM_ECC {NONE}] $portb
set mctl [create_bd_intf_port -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_CTRL]
set_property -dict [list CONFIG.PROTOCOL {AXI4LITE} CONFIG.ADDR_WIDTH {32} \
  CONFIG.DATA_WIDTH {32} CONFIG.HAS_PROT {0}] $mctl
create_bd_port -dir O -type clk clk
create_bd_port -dir O -type rst resetn
set_property CONFIG.ASSOCIATED_BUSIF {M_AXI_CTRL:BRAM_PORTB} [get_bd_ports clk]

set ps $zynq_ultra_ps_e_0
set pl_clk [get_bd_pins $ps/pl_clk0]
connect_bd_net $pl_clk [get_bd_pins $ps/maxihpm0_fpd_aclk] [get_bd_pins $ps/maxihpm1_fpd_aclk] \
  [get_bd_pins $rst/slowest_sync_clk] [get_bd_pins $smc/aclk] [get_bd_pins $bctl/s_axi_aclk] \
  [get_bd_ports clk]
connect_bd_net [get_bd_pins $ps/pl_resetn0] [get_bd_pins $rst/ext_reset_in]
connect_bd_net [get_bd_pins $rst/peripheral_aresetn] [get_bd_pins $smc/aresetn] \
  [get_bd_pins $bctl/s_axi_aresetn] [get_bd_ports resetn]
connect_bd_intf_net [get_bd_intf_pins $ps/M_AXI_HPM0_FPD] [get_bd_intf_pins $smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins $ps/M_AXI_HPM1_FPD] [get_bd_intf_pins $smc/S01_AXI]
connect_bd_intf_net [get_bd_intf_pins $smc/M00_AXI] [get_bd_intf_pins $bctl/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $smc/M01_AXI] $mctl
connect_bd_intf_net [get_bd_intf_pins $bctl/BRAM_PORTA] [get_bd_intf_pins $bram/BRAM_PORTA]
connect_bd_intf_net $portb [get_bd_intf_pins $bram/BRAM_PORTB]

foreach seg [get_bd_addr_segs -of [get_bd_addr_spaces $ps/Data]] { delete_bd_objs $seg }
assign_bd_address -offset 0xA0000000 -range 0x00010000 \
  -target_address_space [get_bd_addr_spaces $ps/Data] [get_bd_addr_segs $bctl/S_AXI/Mem0]
assign_bd_address -offset 0xA0010000 -range 0x00001000 \
  -target_address_space [get_bd_addr_spaces $ps/Data] [get_bd_addr_segs M_AXI_CTRL/Reg]
validate_bd_design
save_bd_design

set bd_file [get_files dd_bd.bd]
generate_target all $bd_file
add_files -norecurse [make_wrapper -files $bd_file -top]
set_property top dd_zcu102_top [current_fileset]
update_compile_order -fileset sources_1

# ---------------------------------------------------------------- implementation
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "synthesis failed" }
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "implementation failed" }

open_run impl_1
report_timing_summary -file $build/timing_summary.rpt
report_utilization -file $build/utilization.rpt
set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
puts "DD: worst setup slack $wns ns"
file copy -force [get_property DIRECTORY [get_runs impl_1]]/dd_zcu102_top.bit $build/dd_zcu102.bit
write_hw_platform -fixed -include_bit -force -file $build/dd_zcu102.xsa
puts "DD: wrote $build/dd_zcu102.bit and $build/dd_zcu102.xsa"
