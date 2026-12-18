// Scan the interior of the 128 x 128 image and compare one edge at a time.
module box_inspector (
    input  wire        clk, rst, start,
    output reg  [13:0] gray_addr,  // 14 bits address 128 * 128 = 16384 byte locations.
    input  wire [7:0]  gray_data,
    output reg         busy, done,
    output reg  [1:0]  result
);
    localparam [10:0] EDGE_THRESHOLD = 160;
    localparam [13:0] MISSING_LIMIT = 96, EXTRA_LIMIT = 96;
    reg [6:0] x, y;  // 7 bits each cover columns and rows 0 through 127.
    wire [13:0] center = {y, x};
    reg [3:0] step;
    reg [13:0] missing, extra;

    (* rom_style = "block" *) reg [0:0] reference_rom [0:16383];
    reg reference_edge;
    initial begin
        $readmemh("reference.mem", reference_rom, 0, 16383);  // Read generated hex tokens into all 16384 entries.
    end
    always @(posedge clk) reference_edge <= reference_rom[center];

    // Step 0 issues the first address. Steps 1-9 consume the preceding
    // address's sample, because gray RAM has a one-clock read latency.
    always @* begin
        case (step)
            0: gray_addr = center - 14'd129;  // Top-left (y-1, x-1).
            1: gray_addr = center - 14'd128;  // Top-center (y-1, x).
            2: gray_addr = center - 14'd127;  // Top-right (y-1, x+1).
            3: gray_addr = center - 14'd1;  // Middle-left (y, x-1).
            5: gray_addr = center + 14'd1;  // Middle-right (y, x+1).
            6: gray_addr = center + 14'd127;  // Bottom-left (y+1, x-1).
            7: gray_addr = center + 14'd128;  // Bottom-center (y+1, x).
            8: gray_addr = center + 14'd129;  // Bottom-right (y+1, x+1).
            default: gray_addr = center;
        endcase
    end

    reg signed [10:0] gx, gy;  // Each gradient is in [-1020, 1020].
    wire signed [10:0] pixel = {3'b000, gray_data};
    wire signed [10:0] double_pixel = pixel <<< 1;  // Left shift by one multiplies by two using wires.
    wire [10:0] abs_gx = gx[10] ? -gx : gx;  // Absolute value of Gx.
    wire [10:0] abs_gy = gy[10] ? -gy : gy;  // Apply the same absolute-value operation to Gy.
    wire test_edge = abs_gx + abs_gy >= EDGE_THRESHOLD;  // 1 if this pixel is an edge.
    wire [13:0] next_missing = missing + (reference_edge && !test_edge);  // Reference edge absent in test adds one.
    wire [13:0] next_extra = extra + (!reference_edge && test_edge);  // Unexpected test edge adds one, otherwise zero.

    always @(posedge clk) begin
        done <= 0;
        if (rst) begin  // Reset has priority and aborts the scan.
            busy <= 0;  // Return to idle; no new image is being inspected.
            result <= 0;  // Clear the stored defect code.
        end else if (!busy) begin
            if (start) begin  // Accept a start pulse only while idle.
                busy <= 1;  // Lock the image against incoming writes.
                x <= 1;  // Skip left boundary, which has no left neighbor.
                y <= 1;  // Skip top boundary, which has no row above it.
                step <= 0;  // Begin by issuing the first neighbor address.
                missing <= 0;  // Clear the missing-edge total for this new image.
                extra <= 0;  // Clear the extra-edge total independently.
            end
        end else if (step == 10) begin
            step <= 0;  // Prepare step 0 for the next center.
            missing <= next_missing;  // Store missing count including this center.
            extra <= next_extra;  // Store extra count including this center.
            if (x == 126 && y == 126) begin
                result <= {next_extra > EXTRA_LIMIT, next_missing > MISSING_LIMIT};  // 00 = PASS.
                busy <= 0;
                done <= 1;
            end else if (x == 126) begin  // End of an interior row; skip its right boundary.
                x <= 1;  // Restart at first interior column.
                y <= y + 1'b1;
            end else x <= x + 1'b1;  // Otherwise scan the next interior column.
        end else begin
            step <= step + 1'b1;  // Advance to the next clock of the Sobel sequence.
            // Sobel kernels (rows top to bottom, columns left to right):
            // Gx = [-1  0 +1; -2  0 +2; -1  0 +1]
            // Gy = [-1 -2 -1;  0  0  0; +1 +2 +1]
            case (step)
                0: begin gx <= 0; gy <= 0; end
                1: begin gx <= gx - pixel; gy <= gy - pixel; end  // Top-left contributes -1 to both gradients.
                2: gy <= gy - double_pixel;  // Top-center contributes -2 to Gy only.
                3: begin gx <= gx + pixel; gy <= gy - pixel; end  // Top-right contributes +1 to Gx and -1 to Gy.
                4: gx <= gx - double_pixel;  // Middle-left contributes -2 to Gx only.
                6: gx <= gx + double_pixel;  // Middle-right contributes +2 to Gx only.
                7: begin gx <= gx - pixel; gy <= gy + pixel; end  // Bottom-left contributes -1 to Gx and +1 to Gy.
                8: gy <= gy + double_pixel;  // Bottom-center contributes +2 to Gy only.
                9: begin gx <= gx + pixel; gy <= gy + pixel; end  // Bottom-right contributes +1 to both.
            endcase
        end
    end
endmodule
