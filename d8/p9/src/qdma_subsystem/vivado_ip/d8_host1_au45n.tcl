# *************************************************************************
#
# Copyright 2020 Xilinx, Inc.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# *************************************************************************
set qdma_0 d8_host1
create_ip -name qdma -vendor xilinx.com -library ip -module_name $qdma_0 -dir ${ip_build_dir}
set_property -dict { 
    CONFIG.mode_selection {Advanced}
    CONFIG.pl_link_cap_max_link_width {X8}
    CONFIG.pl_link_cap_max_link_speed {16.0_GT/s}
    CONFIG.en_transceiver_status_ports {false}
    CONFIG.dsc_byp_mode {Descriptor_bypass_and_internal}
    CONFIG.testname {st}
    CONFIG.pf1_pciebar2axibar_2 {0x0000000000000000}
    CONFIG.pf2_pciebar2axibar_2 {0x0000000000000000}
    CONFIG.pf3_pciebar2axibar_2 {0x0000000000000000}
    CONFIG.dma_reset_source_sel {Phy_Ready}
    CONFIG.pf0_bar2_scale_qdma {Megabytes}
    CONFIG.pf0_bar2_size_qdma {16}
    CONFIG.pf0_device_id {9048}
    CONFIG.pf1_bar2_scale_qdma {Megabytes}
    CONFIG.pf1_bar2_size_qdma {16}
    CONFIG.pf1_device_id {913f}
    CONFIG.pf2_bar2_scale_qdma {Megabytes}
    CONFIG.pf2_bar2_size_qdma {16}
    CONFIG.pf3_bar2_scale_qdma {Megabytes}
    CONFIG.pf3_bar2_size_qdma {16}
    CONFIG.PF0_MSIX_CAP_TABLE_SIZE_qdma {009}
    CONFIG.PF1_MSIX_CAP_TABLE_SIZE_qdma {008}
    CONFIG.PF2_MSIX_CAP_TABLE_SIZE_qdma {008}
    CONFIG.PF3_MSIX_CAP_TABLE_SIZE_qdma {008}
    CONFIG.dma_intf_sel_qdma {AXI_Stream_with_Completion}
    CONFIG.en_axi_mm_qdma {false}
    CONFIG.SYS_RST_N_BOARD_INTERFACE {Custom}
    CONFIG.PCIE_BOARD_INTERFACE {Custom}
    CONFIG.xlnx_ref_board {None}
    CONFIG.copy_pf0 {true}
    CONFIG.pf0_base_class_menu_qdma {Network_controller}
    CONFIG.pf0_class_code_base_qdma {02}
    CONFIG.pf0_class_code_sub_qdma {80}
    CONFIG.pf0_sub_class_interface_menu_qdma {Other_network_controller}
    CONFIG.pf0_class_code_qdma {028000}
    CONFIG.pf1_base_class_menu_qdma {Network_controller}
    CONFIG.pf1_class_code_base_qdma {02}
    CONFIG.pf1_class_code_sub_qdma {80}
    CONFIG.pf1_sub_class_interface_menu_qdma {Other_network_controller}
    CONFIG.pf1_class_code_qdma {028000}
    CONFIG.coreclk_freq {500}
    CONFIG.disable_gt_loc {false}
    CONFIG.pcie_blk_locn {PCIE4C_X0Y0}
    CONFIG.en_gt_selection {true}
    CONFIG.select_quad {GTY_Quad_225}
    CONFIG.vsec_cap_addr {0xe00}
} [get_ips $qdma_0]
set_property CONFIG.tl_pf_enable_reg 1 [get_ips $qdma_0]
set_property CONFIG.num_queues $num_queue [get_ips $qdma_0]
# Fail closed if recustomization silently changes the route, PCI ID or BAR.
foreach {d8_key d8_expected} {
    pcie_blk_locn PCIE4C_X0Y0
    disable_gt_loc false
    en_gt_selection true
    select_quad GTY_Quad_225
    pl_link_cap_max_link_width X8
    pl_link_cap_max_link_speed 16.0_GT/s
    axi_data_width 512_bit
    axisten_freq 250
    dma_intf_sel_qdma AXI_Stream_with_Completion
    en_axi_mm_qdma false
    dma_reset_source_sel Phy_Ready
    tl_pf_enable_reg 1
    pf0_device_id 9048
    pf0_class_code_qdma 028000
    pf0_bar2_type_qdma AXI_Lite_Master
    pf0_bar2_64bit_qdma true
    pf0_bar2_enabled_qdma true
    pf0_bar2_size_qdma 16
    pf0_bar2_scale_qdma Megabytes
} {
    set d8_actual [get_property CONFIG.$d8_key [get_ips $qdma_0]]
    if {$d8_actual ne $d8_expected} {
        error "$qdma_0 $d8_key=$d8_actual, expected $d8_expected"
    }
}
unset d8_key d8_expected d8_actual
