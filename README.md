# FPGA visual defect inspection

A Digilent Nexys A7-100T (`xc7a100tcsg324-1`, 100 MHz) checks a photograph for missing and extra edges. Connect the board's PROG/UART port to the laptop with a USB data cable.

```text
Photo → Python grayscale, center crop and resize → USB-UART → FPGA image RAM
      → Sobel edge detection → fixed reference comparison → PASS or FAIL
      → seven-segment display and LEDs
```

## FPGA logic

The loader stores 128 × 128 grayscale bytes in row-major order. The inspector processes the inner 126 × 126 pixels. It reads one neighborhood sample per clock from synchronous RAM and accumulates the standard 3 × 3 Sobel gradients. A pixel is an edge when `abs(Gx) + abs(Gy) >= 160`. The one-pixel border is skipped.

The inspector compares each edge with the bit at the same position in ROM. A reference-only edge increments the missing count. A test-only edge increments the extra count. Either count over 96 gives FAIL. Otherwise the result is PASS. At 100 MHz, the scan takes about 1.75 ms. UART transfer takes about 1.42 s.

The four right-hand display digits show PASS or FAIL using active-low anodes and segments. The seven-segment S uses the glyph for 5. LD0 means PASS and LD1 means FAIL. The display and LEDs start blank and hold the last completed result during the next inspection. The red CPU RESET button clears the result and aborts work in progress.

| File | Purpose |
| --- | --- |
| `rtl/nexys_top.v` | Board connections, reset synchronization and result display |
| `rtl/uart_rx.v` | UART byte receiver |
| `rtl/image_loader.v` | Frame synchronization, timeout and write addresses |
| `rtl/ram_gray.v` | 16 KiB grayscale image RAM |
| `rtl/box_inspector.v` | Sequential Sobel, reference lookup and classification |
| `rtl/reference.mem` | Fixed 128 × 128 one-bit reference edge map |
| `rtl/seg7_driver.v` | Multiplexed PASS/FAIL display |
| `constraints/nexys_a7_box.xdc` | Nexys A7 pins and 100 MHz clock |
| `vivado/create_projects.tcl`, `vivado/build_all.tcl` | Single FPGA project and batch build |
| `python/send_image.py` | Photo preprocessing and UART demonstration |

## UART protocol

115200 baud, 8 data bits, no parity, one stop bit. Send `A5 5A 54` followed by 16,384 grayscale bytes. A 200 ms gap abandons an incomplete frame. The FPGA ignores input during inspection. The Python sender waits 250 ms before sending a frame, allowing a previous inspection to finish or an incomplete frame to expire.

The internal inspection code is 0 for PASS, 1 for missing edges, 2 for extra edges, and 3 for both. The board displays PASS or FAIL using these codes. The input frame uses a header and a fixed length. It has no pixel checksum.

## Build and demonstrate

From the repository root, with uv, Python 3.13 or newer, and Vivado with Artix-7 support and a valid license:

```sh
uv sync --locked
vivado -mode batch -source vivado/build_all.tcl
```

In Vivado Hardware Manager, connect to the board and program `vivado_build/detector/detector.runs/impl_1/nexys_top.bit`. Timing and DRC reports are in `vivado_build/`. To build through the GUI, source `vivado/create_projects.tcl` in the Tcl Console and select **Generate Bitstream**.

```sh
uv run python -m serial.tools.list_ports
uv run python python/send_image.py --port COM5 real_tests/normal.jpg
uv run python python/send_image.py --port COM5 real_tests/missing.jpg
uv run python python/send_image.py --port COM5 real_tests/extra.jpg
```

Use the port reported for your board, such as `COM5` on Windows or `/dev/ttyUSB1` on Linux. The Python sender prints `Image sent successfully.` after transmitting the image. Read the inspection result from the board's seven-segment display and LEDs. Repeat the command for each photograph.

## Capture and calibrate

Fix the camera and object with a mount or placement marks. Keep the same distance, rotation, dimensions, and center framing. Use consistent, diffuse lighting and keep the entire object inside the center square. Shifts, glare, shadows or focus changes can move edges across the comparison limits. Comparison is pixel-for-pixel and uses no geometric alignment.

The shipped ROM comes from `real_tests/normal.jpg`. For a different setup, take one known-good photo and generate the ROM offline, then rebuild and program the FPGA. To reproduce the shipped ROM, run the same command with `real_tests/normal.jpg`.

```sh
uv run python python/make_reference.py known_good.jpg
```

The supplied photos use different framing. After the center crop, the normal photo has 900 edges, the missing photo has 630, and the extra photo has 1,128. Against the normal reference, the missing photo produced 757 missing and 487 extra edges, while the extra photo produced 765 missing and 993 extra edges. Both produce internal code 3 and display FAIL. Use a fixed setup for demonstrations that need isolated defect codes.

## Simulate

Install Icarus Verilog (`iverilog` and `vvp`), then run:

```sh
uv run python sim/run_all_sims.py
```

The regression checks consecutive frames, partial-frame recovery, reset during inspection, and retry. It sends images through the UART receiver and checks internal inspection codes, edge counts, LEDs and active-low display patterns. It runs aligned normal and defective fixtures against a separately generated ROM, then runs the three supplied photos against the shipped ROM. The simulated UART uses a shorter bit period for speed. The previous square-mode, normalization, rotation, arbitrary-placement, echo and runtime-reference tests are preserved in the original Git history.
