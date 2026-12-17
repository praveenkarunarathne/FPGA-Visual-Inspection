source [file join [file dirname [info script]] create_projects.tcl]
set output [file join $root vivado_build]
launch_runs synth_1 -jobs 4
wait_on_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

set bitfile [file join [get_property DIRECTORY [get_runs impl_1]] nexys_top.bit]
if {![file exists $bitfile]} {
    error "Bitstream generation failed. See the implementation run log."
}
open_run impl_1
report_timing_summary -file [file join $output timing.rpt]
report_utilization -file [file join $output utilization.rpt]
report_drc -file [file join $output drc.rpt]
foreach delay {max min} description {setup hold} {
    set path [get_timing_paths -delay_type $delay -max_paths 1]
    if {![llength $path] || [get_property SLACK $path] < 0} {
        error "Failed ${description} timing. See vivado_build/timing.rpt."
    }
    puts "Worst ${description} slack [get_property SLACK $path] ns"
}
puts "Bitstream: $bitfile"
