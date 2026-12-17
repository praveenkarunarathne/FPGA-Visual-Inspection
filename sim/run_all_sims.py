"""Run the UART-to-result RTL regression with Icarus Verilog."""
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "python"))
from make_reference import sobel_edges, write_mem
from send_image import load_pixels


def fixture(background, ink, missing=False, extra=False):
    image = Image.new("L", (128, 128), background)
    draw = ImageDraw.Draw(image)
    draw.rectangle((25, 25, 102, 102), outline=ink, width=3)
    if missing:
        draw.rectangle((44, 24, 83, 28), fill=background)
    if extra:
        draw.rectangle((44, 44, 83, 46), fill=ink)
    return image.tobytes()


def run_suite(binary, folder, cases):
    reference = [int(token, 16) for token in (folder / "reference.mem").read_text().split()]
    manifest = [str(len(cases))]
    for name, pixels, expected in cases:
        edges = sobel_edges(pixels)
        missing = sum(ref and not edge for ref, edge in zip(reference, edges, strict=True))
        extra = sum(edge and not ref for ref, edge in zip(reference, edges, strict=True))
        code = (missing > 96) + 2 * (extra > 96)
        if code != expected:
            raise AssertionError(f"{name}: expected {expected}, model returned {code}")
        filename = f"{name}.mem"
        write_mem(folder / filename, pixels)
        manifest.append(f"{filename} {expected} {missing} {extra}")
    (folder / "cases.txt").write_text("\n".join(manifest) + "\n")
    subprocess.run(["vvp", str(binary)], cwd=folder, check=True)


def main():
    with TemporaryDirectory() as temp:
        work = Path(temp)
        binary = work / "tb.vvp"
        subprocess.run(
            ["iverilog", "-g2012", "-Wall", "-Wno-timescale", "-s", "tb_top", "-o", str(binary),
             str(ROOT / "sim/tb_top.v"), *map(str, sorted((ROOT / "rtl").glob("*.v")))],
            check=True,
        )

        # A separately rendered scene tests each defect in isolation, with
        # different lighting from its calibration image and known alignment.
        write_mem(work / "reference.mem", sobel_edges(fixture(235, 15)))
        run_suite(binary, work, [
            ("aligned_good", fixture(213, 30), 0),
            ("aligned_missing", fixture(218, 31, missing=True), 1),
            ("aligned_extra", fixture(221, 35, extra=True), 2),
            ("aligned_both", fixture(215, 39, missing=True, extra=True), 3),
            ("blank", bytes([230]) * (128 * 128), 1),
        ])

        # Check the shipped ROM is reproducible and test the unaltered photos.
        photos = ROOT / "real_tests"
        calibration = load_pixels(photos / "normal.jpg")
        write_mem(work / "reference.mem", sobel_edges(calibration))
        shipped = ROOT / "rtl/reference.mem"
        if (work / "reference.mem").read_bytes() != shipped.read_bytes():
            raise AssertionError("Shipped reference ROM differs from real_tests/normal.jpg")
        shutil.copyfile(shipped, work / "reference.mem")
        run_suite(binary, work, [
            ("photo_normal", calibration, 0),
            ("photo_missing", load_pixels(photos / "missing.jpg"), 3),
            ("photo_extra", load_pixels(photos / "extra.jpg"), 3),
        ])


if __name__ == "__main__":
    main()
