# Create the Vivado project used by the GUI and the batch build script.
# Collect the inspection RTL, calibrated reference ROM and board constraints into one project.
# Tcl evaluates square-bracketed commands first and substitutes their returned values into
# the surrounding command. The variables root and directory retain the resulting paths.
# info script returns this script's path; dirname and .. locate the repository root, normalized to an absolute path.
set root [file normalize [file join [file dirname [info script]] ..]]
# file join constructs the build directory path using platform-appropriate path separators.
set directory [file join $root vivado_build detector]
# Create the detector project for the Nexys A7-100T Artix-7 device (CSG324 package, speed grade -1); -force permits rebuilding.
create_project detector $directory -part xc7a100tcsg324-1 -force
# glob finds all RTL .v sources and .mem initialization files. Include both so synthesis can infer the preloaded reference ROM.
add_files -norecurse [glob -directory [file join $root rtl] *.v *.mem]
# Add the board's physical pin and clock constraints to the project's constraint fileset.
add_files -fileset constrs_1 -norecurse [file join $root constraints nexys_a7_box.xdc]
# Choose nexys_top as the design entry point, from which Vivado resolves the instantiated modules.
set_property top nexys_top [get_filesets sources_1]
# Update source compilation order so Vivado sees the design hierarchy correctly.
update_compile_order -fileset sources_1
