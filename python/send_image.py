# Laptop-side tool: turn a photo into 128x128 grayscale bytes and send them over USB-UART.
"""Send one photo to the FPGA for inspection."""
import argparse
import time  # Provides the delay needed between UART frames.

import serial
from PIL import Image, ImageOps


def load_pixels(path):
    with Image.open(path) as photo:
        gray = ImageOps.exif_transpose(photo).convert("L")
        width, height = gray.size
        side = min(width, height)
        left, top = (width - side) // 2, (height - side) // 2
        square = gray.crop((left, top, left + side, top + side))
        return square.resize((128, 128), Image.Resampling.BOX).tobytes()


def send_image(port, pixels):
    with serial.Serial(port, 115200, write_timeout=3) as link:
        time.sleep(0.25)  # Longer than the FPGA 200 ms timeout.
        packet = b"\xA5\x5A\x54" + pixels  # Header A5 5A 54 + 16384 pixels.
        if link.write(packet) != len(packet):
            raise OSError("Incomplete image write")  # Report a failed or partial image transfer.
        link.flush()
        print("Image sent successfully.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", required=True, help="Serial port, e.g. COM5")
    parser.add_argument("photo")  # Require the positional input photo path.
    args = parser.parse_args()
    try:
        send_image(args.port, load_pixels(args.photo))  # Prepare and transmit the image bytes.
    except OSError as error:
        parser.exit(1, f"Error: {error}\n")


if __name__ == "__main__":
    main()  # Start the command-line workflow.
