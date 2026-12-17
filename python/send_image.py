"""Send one photo and print the inspection result returned by the FPGA."""
import argparse
import time

import serial
from PIL import Image, ImageOps

RESULTS = ("PASS", "FAIL - Missing edges", "FAIL - Extra edges",
           "FAIL - Missing and extra edges")


def load_pixels(path):
    with Image.open(path) as photo:
        gray = ImageOps.exif_transpose(photo).convert("L")
        width, height = gray.size
        side = min(width, height)
        left, top = (width - side) // 2, (height - side) // 2
        square = gray.crop((left, top, left + side, top + side))
        return square.resize((128, 128), Image.Resampling.BOX).tobytes()


def inspect(port, pixels):
    with serial.Serial(port, 115200, timeout=3, write_timeout=3) as link:
        # Give a previous partial frame time to expire before sending a header.
        time.sleep(0.25)
        link.reset_input_buffer()
        packet = b"\xA5\x5A\x54" + pixels
        if link.write(packet) != len(packet):
            raise OSError("Incomplete image write")
        link.flush()
        print("Image sent successfully.")

        reply = link.read(3)
        if len(reply) != 3:
            raise OSError("Timed out waiting for the FPGA result")
        header, code, checksum = reply
        if header != 0xB5 or code >= len(RESULTS) or checksum != (header ^ code):
            raise OSError("Invalid FPGA result packet")
        return RESULTS[code]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", required=True, help="Serial port, e.g. COM5")
    parser.add_argument("photo")
    args = parser.parse_args()
    try:
        result = inspect(args.port, load_pixels(args.photo))
    except OSError as error:
        parser.exit(1, f"Error: {error}\n")
    print(f"FPGA result: {result}")


if __name__ == "__main__":
    main()
