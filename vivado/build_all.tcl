# Build the detector project into a programmable bitstream and report hardware resource/timing results.
# Run this script in Vivado batch mode. Errors stop the build and identify failed output or timing.
# Tcl substitutes $variable with its value and uses braces to group code or conditions.
# Synthesis creates a logical circuit. Implementation assigns that circuit to physical FPGA
# resources and routes connections before the bitstream encodes the hardware configuration.
# Execute the project-creation script relative to this script's directory; it also defines the root variable.
source [file join [file dirname [info script]] create_projects.tcl]
# Choose the vivado_build folder for the generated reports.
set output [file join $root vivado_build]
# Start synthesis, translating RTL into FPGA-supported logic and memory resources; allow four parallel jobs.
launch_runs synth_1 -jobs 4
# Wait for synthesis to finish before launching implementation, which needs its netlist.
wait_on_run synth_1
# Run implementation (mapping, placement and routing) through bitstream generation using four jobs.
launch_runs impl_1 -to_step write_bitstream -jobs 4
# Wait until implementation and bitstream generation have completed.
wait_on_run impl_1

# Find the implementation run directory and construct the expected output bitstream path.
set bitfile [file join [get_property DIRECTORY [get_runs impl_1]] nexys_top.bit]
# Check whether the requested bitstream exists before using or reporting it.
if {![file exists $bitfile]} {
    # Raise a Tcl error and stop if bitstream generation did not produce the expected file.
    error "Bitstream generation failed. See the implementation run log."
}
# Open the implemented design so the reports use the actual placed-and-routed circuitry.
open_run impl_1
# Save the timing summary, including whether signals meet clock setup and hold requirements.
report_timing_summary -file [file join $output timing.rpt]
# Save the utilization report showing consumed FPGA resources such as LUTs, registers and block RAM.
report_utilization -file [file join $output utilization.rpt]
# Save design rule checks covering physical and electrical implementation rules.
report_drc -file [file join $output drc.rpt]
# Iterate through the paired values max/setup and min/hold to check both forms of timing.
# Setup checks that data arrives early enough for the next sampling edge. Hold checks
# that data remains stable long enough after a sampling edge.
foreach delay {max min} description {setup hold} {
    # Ask Vivado for the worst timing path for the selected delay type (maximum for setup, minimum for hold).
    set path [get_timing_paths -delay_type $delay -max_paths 1]
    # Fail when no path is returned or its slack is negative; slack is the timing margin in ns.
    if {![llength $path] || [get_property SLACK $path] < 0} {
        # Raise an error naming the timing check that failed and point to the detailed report.
        error "Failed ${description} timing. See vivado_build/timing.rpt."
    }
    # Print the worst nonnegative timing margin for each of the two checks.
    puts "Worst ${description} slack [get_property SLACK $path] ns"
}
# Print the bitstream path so the operator knows which file to program onto the board.
puts "Bitstream: $bitfile"
