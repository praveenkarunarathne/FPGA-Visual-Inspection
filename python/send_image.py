# Laptop-side tool: turn a photo into 128x128 grayscale bytes and send them over USB-UART.
# The FPGA performs inspection and returns a three-byte result which this script validates.
"""Send one photo and print the inspection result returned by the FPGA."""
import argparse  # Standard library parser for terminal arguments and help text.
import time  # Provides the delay needed between UART frames.

import serial  # pyserial opens and communicates with the board's serial port.
from PIL import Image, ImageOps  # Pillow loads and transforms photos into grayscale pixel bytes.

# Tuple indexes match FPGA codes 0-3, so Python can display the decoded hardware result.
RESULTS = ("PASS", "FAIL - Missing edges", "FAIL - Extra edges",
           "FAIL - Missing and extra edges")  # Code 3 means both mismatch limits were exceeded.


# Accept a photo path and return precisely 16384 grayscale bytes in row-major order.
# This shared preprocessing keeps live images and offline reference images comparable.
def load_pixels(path):
    with Image.open(path) as photo:  # Open the photo and automatically close the file at block exit.
        # EXIF metadata may describe a camera rotation without changing stored pixel order.
        # Applying it first puts the photo in its intended orientation before selecting the crop.
        gray = ImageOps.exif_transpose(photo).convert("L")  # Apply camera EXIF orientation, then convert to 8-bit grayscale (L).
        width, height = gray.size  # Read the image dimensions in pixels after orientation correction.
        side = min(width, height)  # Use the shorter side so the center square fits within the photograph.
        left, top = (width - side) // 2, (height - side) // 2  # Integer division locates the centered crop's top-left corner.
        square = gray.crop((left, top, left + side, top + side))  # Crop using (left, upper, right, lower) coordinates, excluding right/lower.
        # Resize to the FPGA's fixed 128x128 dimensions using Pillow's BOX area filter.
        # When shrinking the photograph, BOX averages contributions from input pixels in each output region.
        # tobytes emits one intensity byte per pixel, left to right, top to bottom.
        return square.resize((128, 128), Image.Resampling.BOX).tobytes()


# Send preprocessed pixels through the given serial port and return the FPGA's decoded result.
# The live sender performs preprocessing and communication; classification happens in hardware.
def inspect(port, pixels):
    # Open at 115200 baud (pyserial defaults to 8 data bits, no parity, one stop bit).
    # Read and write timeouts are three seconds; the context manager closes the link on exit.
    with serial.Serial(port, 115200, timeout=3, write_timeout=3) as link:
        # Give a previous partial frame time to expire before sending a header.
        time.sleep(0.25)  # 250 ms exceeds the FPGA's 200 ms incomplete-frame timeout.
        link.reset_input_buffer()  # Discard stale received bytes so the next read belongs to this request.
        # Each pixel is a raw byte; framing uses the fixed image length with no payload checksum.
        # The three header bytes plus 16384 grayscale bytes make a 16387-byte packet. With
        # ten serial bits per byte at 115200 baud, the wire transfer takes about 1.42 seconds.
        packet = b"\xA5\x5A\x54" + pixels  # Prefix the 16384-byte payload with A5, 5A sync and 54 image command.
        if link.write(packet) != len(packet):  # Check that the serial write accepted the entire frame.
            raise OSError("Incomplete image write")  # Report a failed or partial transfer instead of trusting a reply.
        link.flush()  # Wait until queued outgoing bytes are written by the serial driver.
        print("Image sent successfully.")  # Report successful image transmission to the operator.

        reply = link.read(3)  # Read up to three reply bytes (B5, code, XOR) within the timeout.
        if len(reply) != 3:  # A short reply means the expected packet did not arrive in time.
            raise OSError("Timed out waiting for the FPGA result")  # Raise an I/O error to the command-line error handler.
        header, code, checksum = reply  # Unpack the three byte values as integers.
        # Check the B5 marker, valid code range, and XOR checksum. XOR combines the header/code
        # bit by bit and detects some transmission errors in the reply.
        if header != 0xB5 or code >= len(RESULTS) or checksum != (header ^ code):
            raise OSError("Invalid FPGA result packet")  # Reject corrupt or unexpected responses.
        return RESULTS[code]  # Use the validated code as an index into the result messages.


# Command-line entry point: collect options, preprocess the photo, send it and print the result.
def main():
    parser = argparse.ArgumentParser(description=__doc__)  # Use the module docstring for the command's description and help.
    parser.add_argument("--port", required=True, help="Serial port, e.g. COM5")  # Require the serial port name (e.g. COM5 or /dev/ttyUSB1).
    parser.add_argument("photo")  # Require the positional input photo path.
    args = parser.parse_args()  # Parse and validate the supplied command-line arguments.
    try:  # Handle image-file and serial I/O errors in one place.
        result = inspect(args.port, load_pixels(args.photo))  # Prepare the pixels, then wait for the hardware result.
    except OSError as error:  # Catch I/O errors raised by image loading or communication.
        parser.exit(1, f"Error: {error}\n")  # Exit with failure status 1 and a readable error message.
    print(f"FPGA result: {result}")  # Show the FPGA's validated classification to the operator.


if __name__ == "__main__":  # Run main only when executed directly, so imports can reuse helpers.
    main()  # Start the command-line workflow.
