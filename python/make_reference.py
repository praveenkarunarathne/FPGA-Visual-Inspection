# This offline tool shares preprocessing with send_image.py and matches the FPGA Sobel rule.
# It writes the calibrated one-bit edge map to rtl/reference.mem for the next FPGA build.
"""Generate the fixed Sobel ROM from a known-good photo."""
import argparse  # Parse the known-good photo path from the command line.
from pathlib import Path  # Build paths relative to this script on different operating systems.

from send_image import load_pixels  # Reuse exactly the same preprocessing as the live image sender.

ROOT = Path(__file__).resolve().parents[1]  # Resolve the repository root (two directory levels above the file).
# __file__ names this script, resolve() makes its path absolute, and parents[1]
# reaches the repository above python/ even when the script is launched elsewhere.
# This weighted grayscale difference cutoff must match hardware so both classify edges alike.
EDGE_THRESHOLD = 160  # Keep in sync with box_inspector.v.


# Accept a flat sequence of 128x128 grayscale bytes and return one byte (0 or 1) per edge.
# This software model generates the fixed known-good reference offline, before FPGA synthesis.
# Like the hardware, it uses opposite weighted sides of a 3x3 neighborhood to measure
# brightness changes. Python integers can represent negative gradients directly.
def sobel_edges(pixels):
    edges = bytearray(128 * 128)  # Initialize all 16384 edge values to zero, including the skipped border.
    for y in range(1, 127):  # Visit rows 1-126, where a complete 3x3 neighborhood exists.
        for x in range(1, 127):  # Visit columns 1-126 for the same boundary reason.
            i = y * 128 + x  # Convert row and column to the flat byte index using a 128-pixel stride.
            tl, tc, tr = pixels[i-129:i-126]  # Slice top-left, top-center and top-right from the previous row.
            ml, _, mr = pixels[i-1:i+2]  # Slice middle row; ignore the center because its Sobel weight is zero.
            bl, bc, br = pixels[i+127:i+130]  # Slice bottom-left, bottom-center and bottom-right from the next row.
            gx = (tr + 2 * mr + br) - (tl + 2 * ml + bl)  # Gx subtracts weighted left column from right; middle neighbors weigh twice.
            gy = (bl + 2 * bc + br) - (tl + 2 * tc + tr)  # Gy subtracts weighted top row from bottom; center neighbors weigh twice.
            edges[i] = abs(gx) + abs(gy) >= EDGE_THRESHOLD  # Use |Gx|+|Gy| as in RTL; Python stores the Boolean as 0 or 1.
    return edges  # Return the whole map in the same address order as the grayscale image.


# Write a sequence of numeric values to a file containing hexadecimal memory tokens.
# The same helper also writes grayscale fixtures for simulation.
def write_mem(path, values):
    # Hex tokens separated by spaces, with one image row per line. The length of a token
    # depends on the value, so reference bits appear as 0 or 1 and grayscale bytes as 0-ff.
    # $readmemh reads the whitespace-separated values into consecutively addressed words.
    with path.open("w", encoding="ascii", newline="\n") as output:  # Overwrite the output with ASCII and consistent LF line endings.
        for start in range(0, len(values), 128):  # Visit each row start in steps of 128 entries.
            row = values[start:start+128]  # Take the next 128 values (one row).
            output.write(" ".join(f"{value:x}" for value in row) + "\n")  # Format each value in hex, separate with spaces, then end the row.


# Command-line workflow for converting one known-good photo into the fixed reference ROM.
def main():
    parser = argparse.ArgumentParser(description=__doc__)  # Use the module description to populate terminal help.
    parser.add_argument("photo")  # Require the path of the calibration photo.
    args = parser.parse_args()  # Parse the command-line input.
    edges = sobel_edges(load_pixels(args.photo))  # Preprocess the photo and calculate its reference Sobel edge map.
    # any() is true when at least one array entry is nonzero, indicating a usable edge map.
    if not any(edges):  # Reject a calibration with zero detected edges.
        parser.error("The calibration image has no edges at the configured threshold")  # Report invalid calibration via argparse and exit before writing.
    write_mem(ROOT / "rtl/reference.mem", edges)  # Write the ROM that Vivado embeds in the FPGA bitstream after rebuilding.


if __name__ == "__main__":  # Allow other modules to import the reference functions safely.
    main()  # Only a direct script invocation generates the ROM file.
