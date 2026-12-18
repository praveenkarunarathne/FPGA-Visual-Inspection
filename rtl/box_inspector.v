// Scan the interior of the 128 x 128 image and compare one edge at a time.
// Reads grayscale RAM, builds a Sobel edge bit and compares it with a calibrated ROM.
// Each interior pixel takes 11 clocks (174636 clocks for the whole 126x126 interior,
// about 1.75 ms at 100 MHz). The final two result bits identify missing and extra edges.
// A wire carries a driven signal; a reg can be assigned inside an always block.
// Whether a reg becomes a flip-flop depends on the block's clocking.
module box_inspector (
    // clk is the system clock; rst is active high; start requests a scan of a complete image.
    input  wire        clk, rst, start,
    output reg  [13:0] gray_addr,  // 14 bits address 128 * 128 = 16384 byte locations.
    input  wire [7:0]  gray_data,  // One unsigned grayscale sample (0 black, 255 white).
    // busy prevents the loader from overwriting the image; done pulses once after classification.
    output reg         busy, done,
    output reg  [1:0]  result  // Bit 0 = missing defect; bit 1 = extra defect; 00 = PASS.
);
    // The gradient magnitude uses units of weighted grayscale difference. At least 160 means edge.
    // 11 unsigned bits can hold the magnitude bound 2040; the calibration script uses the same cutoff.
    localparam [10:0] EDGE_THRESHOLD = 160;
    // Allow up to 96 mismatched pixels of each type independently. A count above 96 fails.
    // These are pixel counts; the repository does not document how the limits were calibrated.
    localparam [13:0] MISSING_LIMIT = 96, EXTRA_LIMIT = 96;
    reg [6:0] x, y;  // 7 bits each cover columns and rows 0 through 127.
    // Concatenation places y in the upper seven bits, giving y*128+x without a multiplier.
    // The wire declaration with an initializer acts as a continuous assignment. The address
    // follows x and y whenever either coordinate changes.
    wire [13:0] center = {y, x};
    // The scan controller uses busy as its idle/active state and step as its active substate.
    // Four bits encode steps 0-10. When stopped, busy is zero; a new start resets the step.
    // Step 0 requests the first sample, steps 1-9 accumulate, step 10 compares and advances.
    reg [3:0] step;
    reg [13:0] missing, extra;  // 14 bits cover all 126*126 = 15876 inspected pixels.

    // One bit per image position, with a Vivado hint to infer block ROM.
    // Each memory word is [0:0] (a single bit), so the ROM needs one bit per pixel.
    // The fixed map describes expected edges from a known-good, identically preprocessed photo.
    // A displaced object may produce both missing and extra edges because there is no alignment.
    (* rom_style = "block" *) reg [0:0] reference_rom [0:16383];
    reg reference_edge;  // Flip-flop holding the ROM read result for the current center.
    // Initialization supplies the ROM contents at simulation start and in the FPGA bitstream.
    initial begin
        $readmemh("reference.mem", reference_rom, 0, 16383);  // Read generated hex tokens into all 16384 entries.
    end
    // The rising clock edge captures the selected reference bit. It is available after the edge.
    // Because the center is held throughout the neighborhood scan, it is ready before step 10.
    always @(posedge clk) reference_edge <= reference_rom[center];

    // Step 0 issues the first address. Steps 1-9 consume the preceding
    // address's sample, because gray RAM has a one-clock read latency.
    // Combinational logic uses blocking assignments (=), so the address follows step and center.
    // This case becomes an address multiplexer; the default covers every unused step.
    always @* begin
        // One row stride is 128 addresses; adding or subtracting one moves horizontally.
        case (step)
            0: gray_addr = center - 14'd129;  // Top-left (y-1, x-1).
            1: gray_addr = center - 14'd128;  // Top-center (y-1, x).
            2: gray_addr = center - 14'd127;  // Top-right (y-1, x+1).
            3: gray_addr = center - 14'd1;  // Middle-left (y, x-1).
            5: gray_addr = center + 14'd1;  // Middle-right (y, x+1).
            6: gray_addr = center + 14'd127;  // Bottom-left (y+1, x-1).
            7: gray_addr = center + 14'd128;  // Bottom-center (y+1, x).
            8: gray_addr = center + 14'd129;  // Bottom-right (y+1, x+1).
            default: gray_addr = center;  // Center at step 4 (weight zero); safe default otherwise.
        endcase
    end

    // Signed two's complement accumulators allow both dark-to-light and light-to-dark changes.
    // 11 signed bits cover -1024 to 1023; each positive/negative kernel half weighs at most 4*255.
    reg signed [10:0] gx, gy;  // Each gradient is in [-1020, 1020].
    // Zero-extend the unsigned 8-bit sample to a nonnegative signed 11-bit value before subtraction.
    // Padding with zeros keeps values such as 255 positive. Extending a signed negative value
    // would instead require copying its sign bit into the new upper bits.
    wire signed [10:0] pixel = {3'b000, gray_data};
    wire signed [10:0] double_pixel = pixel <<< 1;  // Left shift by one multiplies by two using wires.
    // The top bit is the sign bit. Negate negative Gx to get an unsigned nonnegative magnitude.
    // The minus operator forms the two's complement (invert the bits and add one).
    // Each ternary expression selects the original or negated gradient through a multiplexer.
    wire [10:0] abs_gx = gx[10] ? -gx : gx;
    wire [10:0] abs_gy = gy[10] ? -gy : gy;  // Apply the same absolute-value operation to Gy.
    // Approximate Euclidean gradient strength by |Gx|+|Gy| to avoid square roots and multipliers.
    // A comparator produces one binary edge bit, ignoring the direction of the brightness change.
    wire test_edge = abs_gx + abs_gy >= EDGE_THRESHOLD;
    // These combinational adders calculate the would-be counts for this center.
    // Matching edge bits contribute zero to both counts. Only step 10 stores these sums,
    // so intermediate gradients during the neighborhood scan cannot affect the totals.
    wire [13:0] next_missing = missing + (reference_edge && !test_edge);  // Reference edge absent in test adds one, otherwise zero.
    wire [13:0] next_extra = extra + (!reference_edge && test_edge);  // Unexpected test edge adds one, otherwise zero.

    // Rising-edge logic stores scan state, sums and results in flip-flops. Nonblocking assignments
    // (<=) use pre-edge values and update registers together after the clock edge.
    always @(posedge clk) begin
        done <= 0;  // Default done low so a completed scan gives a single-cycle pulse.
        if (rst) begin  // Reset has priority and aborts the scan.
            busy <= 0;  // Return to idle; no new image is being inspected.
            result <= 0;  // Clear the stored defect code.
            // Coordinates and counts need no reset here because start initializes them before use,
            // and step 0 clears both gradient registers before consuming any samples.
        end else if (!busy) begin  // Idle waits for the loader to finish receiving an image.
            if (start) begin  // Accept a start pulse only while idle.
                busy <= 1;  // Lock the image against incoming writes.
                x <= 1;  // Skip left boundary, which has no left neighbor.
                y <= 1;  // Skip top boundary, which has no row above it.
                step <= 0;  // Begin by issuing the first neighbor address.
                missing <= 0;  // Clear the missing-edge total for this new image.
                extra <= 0;  // Clear the extra-edge total independently.
            end
        // At step 10 all eight weighted neighbors have been consumed and both gradients are complete.
        end else if (step == 10) begin
            step <= 0;  // Prepare step 0 for the next center.
            missing <= next_missing;  // Store missing count including this center.
            extra <= next_extra;  // Store extra count including this center.
            if (x == 126 && y == 126) begin  // Bottom-right interior pixel is the last valid center.
                // Use next counts so the final pixel participates in classification. Concatenation forms
                // codes 0 (PASS), 1 (missing), 2 (extra), 3 (both). Equality to a limit still passes.
                result <= {next_extra > EXTRA_LIMIT, next_missing > MISSING_LIMIT};
                busy <= 0;  // Release the scan lock. The done pulse keeps input blocked for one more clock.
                done <= 1;  // Tell the top level to mark the board result as valid.
            end else if (x == 126) begin  // End of an interior row; skip its right boundary.
                x <= 1;  // Restart at first interior column.
                y <= y + 1'b1;  // Move one row down; y stops at 126 to avoid out-of-image reads.
            end else x <= x + 1'b1;  // Otherwise scan the next interior column.
        // For steps 0-9, issue the next address while consuming the previous RAM output.
        end else begin
            step <= step + 1'b1;  // Advance to the next clock of the Sobel sequence.
            // Sobel kernels (rows top to bottom, columns left to right):
            // Gx = [-1  0 +1; -2  0 +2; -1  0 +1]
            // Gy = [-1 -2 -1;  0  0  0; +1 +2 +1]
            // Gx measures brightness change from left to right (vertical edges);
            // Gy measures change from top to bottom (horizontal edges).
            // The 3x3 window measures changes across a center while smoothing along the edge.
            // The weights 1, 2, 1 emphasize the central row/column when measuring change;
            // the opposite sides are subtracted and the center has zero weight.
            // Each case consumes the output from the address issued one clock earlier.
            case (step)
                0: begin gx <= 0; gy <= 0; end  // Clear both sums while RAM captures the top-left address.
                1: begin gx <= gx - pixel; gy <= gy - pixel; end  // Top-left contributes -1 to both gradients.
                2: gy <= gy - double_pixel;  // Top-center contributes -2 to Gy only.
                3: begin gx <= gx + pixel; gy <= gy - pixel; end  // Top-right contributes +1 to Gx and -1 to Gy.
                // Middle-left contributes -2 to Gx. Step 5 has no assignment because the center
                // has zero weight, so both sums retain their values while RAM advances to middle-right.
                4: gx <= gx - double_pixel;
                6: gx <= gx + double_pixel;  // Middle-right contributes +2 to Gx only.
                7: begin gx <= gx - pixel; gy <= gy + pixel; end  // Bottom-left contributes -1 to Gx and +1 to Gy.
                8: gy <= gy + double_pixel;  // Bottom-center contributes +2 to Gy only.
                9: begin gx <= gx + pixel; gy <= gy + pixel; end  // Bottom-right contributes +1 to both; sums settle before step 10.
            endcase
        end
    end
endmodule
