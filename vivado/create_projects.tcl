set root [file normalize [file join [file dirname [info script]] ..]]
set directory [file join $root vivado_build detector]
create_project detector $directory -part xc7a100tcsg324-1 -force
add_files -norecurse [glob -directory [file join $root rtl] *.v *.mem]
add_files -fileset constrs_1 -norecurse [file join $root constraints nexys_a7_box.xdc]
set_property top nexys_top [get_filesets sources_1]
update_compile_order -fileset sources_1
