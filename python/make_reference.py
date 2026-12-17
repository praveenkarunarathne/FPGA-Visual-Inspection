"""Generate the fixed Sobel ROM from a known-good photo."""
import argparse
from pathlib import Path

from send_image import load_pixels

ROOT = Path(__file__).resolve().parents[1]
EDGE_THRESHOLD = 160  # Keep in sync with box_inspector.v.


def sobel_edges(pixels):
    edges = bytearray(128 * 128)
    for y in range(1, 127):
        for x in range(1, 127):
            i = y * 128 + x
            tl, tc, tr = pixels[i-129:i-126]
            ml, _, mr = pixels[i-1:i+2]
            bl, bc, br = pixels[i+127:i+130]
            gx = (tr + 2 * mr + br) - (tl + 2 * ml + bl)
            gy = (bl + 2 * bc + br) - (tl + 2 * tc + tr)
            edges[i] = abs(gx) + abs(gy) >= EDGE_THRESHOLD
    return edges


def write_mem(path, values):
    # Hex tokens separated by spaces, with one image row per line.
    with path.open("w", encoding="ascii", newline="\n") as output:
        for start in range(0, len(values), 128):
            row = values[start:start+128]
            output.write(" ".join(f"{value:x}" for value in row) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("photo")
    args = parser.parse_args()
    edges = sobel_edges(load_pixels(args.photo))
    if not any(edges):
        parser.error("The calibration image has no edges at the configured threshold")
    write_mem(ROOT / "rtl/reference.mem", edges)


if __name__ == "__main__":
    main()
