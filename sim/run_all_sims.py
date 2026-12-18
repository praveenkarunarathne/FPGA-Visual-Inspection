# Generate test images and expected counts using a software Sobel model, then run tb_top.v against the RTL.
# The simulator checks the internal defect code, edge counts and board outputs, and exits with an error on a failed assertion.
"""Run the UART-to-result RTL regression with Icarus Verilog."""
from pathlib import Path  # Construct portable paths to fixtures, RTL and temporary files.
import shutil  # Copy the shipped ROM into the simulator working directory.
import subprocess  # Launch Icarus compiler and simulator as child processes.
import sys  # Adjust Python's import search path to find shared project scripts.
from tempfile import TemporaryDirectory  # Create a temporary workspace that is cleaned up on exit.

from PIL import Image, ImageDraw  # Pillow creates deterministic grayscale images and draws test defects.

ROOT = Path(__file__).resolve().parents[1]  # Locate the root independently of the current working directory.
sys.path.insert(0, str(ROOT / "python"))  # Add the project's Python directory so local helper imports work.
from make_reference import sobel_edges, write_mem  # Use the software Sobel model and hex memory writer.
from send_image import load_pixels  # Reuse the actual photo preprocessing used in the demonstration.


# Return a 128x128 aligned square fixture with selectable missing and extra marks.
# background and ink are grayscale intensities; Boolean flags activate each defect.
def fixture(background, ink, missing=False, extra=False):
    image = Image.new("L", (128, 128), background)  # Create a uniform grayscale canvas of the required image dimensions.
    draw = ImageDraw.Draw(image)  # Get a drawing interface for modifying the image.
    draw.rectangle((25, 25, 102, 102), outline=ink, width=3)  # Draw a three-pixel outline of the centered square.
    if missing:  # Optionally simulate a gap in the top edge.
        draw.rectangle((44, 24, 83, 28), fill=background)  # Paint over part of the outline using the background intensity.
    if extra:  # Optionally add a foreign mark inside the square.
        draw.rectangle((44, 44, 83, 46), fill=ink)  # Draw the extra horizontal ink stroke.
    return image.tobytes()  # Return row-major grayscale bytes for UART stimulus.


# Run one suite with a compiled simulation executable, its working folder and
# (name, pixel bytes, independently expected defect code) tuples.
# The known code checks the model, and the model's exact counts check the RTL through the testbench.
def run_suite(binary, folder, cases):
    # Read hexadecimal reference bits, splitting whitespace to obtain one integer per pixel.
    reference = [int(token, 16) for token in (folder / "reference.mem").read_text().split()]
    # The manifest passes expected results from Python to the simulation without altering RTL.
    manifest = [str(len(cases))]  # First manifest field tells the Verilog testbench how many cases follow.
    for name, pixels, expected in cases:  # Prepare each named image and its expected outputs.
        edges = sobel_edges(pixels)  # Compute the predicted edges with the software model.
        missing = sum(ref and not edge for ref, edge in zip(reference, edges, strict=True))  # Count reference-only edges; strict zip rejects unequal image lengths.
        extra = sum(edge and not ref for ref, edge in zip(reference, edges, strict=True))  # Count test-only edges independently, using corresponding positions.
        code = (missing > 96) + 2 * (extra > 96)  # Build code bit 0 from missing >96, bit 1 from extra >96.
        if code != expected:  # Check that the fixture really exercises the intended classification.
            raise AssertionError(f"{name}: expected {expected}, model returned {code}")  # Fail before simulation if the expected outcome disagrees with the model.
        filename = f"{name}.mem"  # Create a named hex memory file for the testbench.
        write_mem(folder / filename, pixels)  # Store the grayscale bytes as tokens readable by Verilog readmemh.
        manifest.append(f"{filename} {expected} {missing} {extra}")  # Add filename, expected code and exact mismatch counts to the manifest.
    (folder / "cases.txt").write_text("\n".join(manifest) + "\n")  # Write one case per line in the format read by the testbench.
    # Run vvp with cwd set so relative ROM/manifest paths resolve. check=True raises on nonzero
    # exit (including testbench fatal errors). The testbench prints results directly to the terminal.
    subprocess.run(["vvp", str(binary)], cwd=folder, check=True)


# Compile the full RTL once and run aligned fixtures and real photographs in separate suites.
def main():
    with TemporaryDirectory() as temp:  # Temporary directory isolates generated simulation artifacts from source files.
        work = Path(temp)  # Convert the temporary directory name to a Path object.
        binary = work / "tb.vvp"  # Choose the output name for the compiled Icarus simulation.
        # Compile with SystemVerilog 2012 support, warnings enabled except timescale warnings,
        # tb_top as root, and -o specifying the output file.
        subprocess.run(
            ["iverilog", "-g2012", "-Wall", "-Wno-timescale", "-s", "tb_top", "-o", str(binary),
             # Supply the testbench then all RTL .v files in deterministic sorted order.
             # map converts Path objects to strings and * expands them into separate command arguments.
             str(ROOT / "sim/tb_top.v"), *map(str, sorted((ROOT / "rtl").glob("*.v")))],
            check=True,  # Stop if compilation returns an error.
        )

        # A separately rendered scene tests each defect in isolation, with
        # different lighting from its calibration image and known alignment.
        write_mem(work / "reference.mem", sobel_edges(fixture(235, 15)))  # Generate a separate reference from an aligned bright-background square.
        run_suite(binary, work, [  # Run the aligned suite using the just-generated reference map.
            ("aligned_good", fixture(213, 30), 0),  # Same geometry at changed brightness should pass (code 0).
            ("aligned_missing", fixture(218, 31, missing=True), 1),  # A top-edge gap should exceed only the missing limit (code 1).
            ("aligned_extra", fixture(221, 35, extra=True), 2),  # An interior mark should exceed only the extra limit (code 2).
            ("aligned_both", fixture(215, 39, missing=True, extra=True), 3),  # Combine the two defects and expect both flags (code 3).
            ("blank", bytes([230]) * (128 * 128), 1),  # Uniform image has no edges, so expect missing edges only.
        ])

        # Check the shipped ROM is reproducible and test the unaltered photos.
        photos = ROOT / "real_tests"  # Locate the supplied source photos.
        calibration = load_pixels(photos / "normal.jpg")  # Preprocess the normal photo just as the laptop sender would.
        write_mem(work / "reference.mem", sobel_edges(calibration))  # Regenerate its ROM in temporary storage.
        shipped = ROOT / "rtl/reference.mem"  # Locate the original tracked reference memory.
        if (work / "reference.mem").read_bytes() != shipped.read_bytes():  # Check the generated bytes exactly match the shipped reference.
            raise AssertionError("Shipped reference ROM differs from real_tests/normal.jpg")  # Abort if calibration provenance or preprocessing has changed.
        shutil.copyfile(shipped, work / "reference.mem")  # Use the actual shipped reference for the photo regression.
        run_suite(binary, work, [  # Run the same compiled testbench with the real photo suite.
            ("photo_normal", calibration, 0),  # The reference photo should match its own map exactly.
            ("photo_missing", load_pixels(photos / "missing.jpg"), 3),  # The missing photo is differently framed, so both flags are expected.
            ("photo_extra", load_pixels(photos / "extra.jpg"), 3),  # The extra photo also exceeds both fixed-position mismatch limits.
        ])


if __name__ == "__main__":  # Avoid running the suite when this module is imported.
    main()  # Execute the regression from the command line.
