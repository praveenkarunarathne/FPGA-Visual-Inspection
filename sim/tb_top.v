// Exercise the complete board design with simulated UART frames and Python-generated fixtures.
// The testbench checks replies, exact edge counts, LEDs, display scanning, timeout and reset recovery.
// Tasks, delays, file operations and assertions here run in the simulator; they do not become FPGA hardware.
// Simulation time unit is 1 ns and delay rounding precision is 1 ps.
`timescale 1ns/1ps
// The testbench has no external ports because it generates stimulus and observes the DUT internally.
module tb_top;
    // Shorten UART bits to 8 clocks and the gap timeout to 800 clocks so regression runs faster.
    // At the simulated 100 MHz clock these are 80 ns per UART bit and an 8 us inter-byte gap.
    localparam CPB = 8, TIMEOUT = 800;
    // Initialize the virtual clock low.
    reg clk = 0;
    // Toggle every 5 ns to produce a 10 ns period (100 MHz). The # delay is simulation-only.
    always #5 clk = ~clk;
    // Begin with active-low reset pressed and the incoming UART line idle high.
    reg resetn = 0, rx = 1;
    // Observe the outgoing UART reply and the active-low decimal point.
    wire tx, dp;
    // Observe PASS on bit 0 and FAIL on bit 1.
    wire [1:0] led;
    // Collect the seven cathodes in order g through a, with a at bit 0.
    wire [6:0] seg;
    // Observe the eight active-low digit enables.
    wire [7:0] an;

    // DUT means device under test. Override the board defaults with the shorter test timing.
    nexys_top #(.CLKS_PER_BIT(CPB), .TIMEOUT(TIMEOUT)) dut (
        // Connect the generated clock/reset and simulated laptop TX to the board; capture its outgoing UART.
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .UART_TXD_IN(rx), .UART_RXD_OUT(tx),
        // Connect the LED, digit-enable and decimal-point outputs to the testbench signals.
        .LED(led), .AN(an), .DP(dp),
        // Capture cathodes a-d in bits 0-3.
        .CA(seg[0]), .CB(seg[1]), .CC(seg[2]), .CD(seg[3]),
        // Capture cathodes e-g in bits 4-6 to match the driver's packed glyph ordering.
        .CE(seg[4]), .CF(seg[5]), .CG(seg[6])
    );

    // Store one 8-bit test pixel per location, with 16384 locations for the full 128x128 image.
    reg [7:0] image [0:16383];
    // 32-bit simulation integers hold the file handle, case count, loop index, expected code and two mismatch counts.
    integer manifest, cases, index, code, missing, extra;
    // Reserve 256 bits (32 bytes) for the fixture filename read from the manifest.
    reg [255:0] filename;
    // Remember the last LED pattern, initially blank, to check that it persists during a new inspection.
    reg [1:0] previous_led = 0;

    // Emulate the laptop sending one 8N1 byte. A task can consume simulation time while it runs.
    task send_byte(input [7:0] value);
        // Index the eight data bits using a simulation loop variable.
        integer bit_index;
        begin
            // Drive the start bit low using a blocking assignment to change the stimulus immediately.
            rx = 0;
            // Hold each serial bit for CPB clock periods; falling edges avoid competing with DUT rising-edge logic.
            repeat (CPB) @(negedge clk);
            // Transmit all eight bits in increasing index order, least significant bit first.
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                // Place the chosen data bit on the serial line.
                rx = value[bit_index];
                // Hold this data bit for its complete bit period.
                repeat (CPB) @(negedge clk);
            end
            // Drive the required high stop bit.
            rx = 1;
            // Finish the stop-bit interval before returning to the caller.
            repeat (CPB) @(negedge clk);
        end
    endtask

    // Decode one byte from the FPGA serial output and return it through the task's output argument.
    task receive_byte(output [7:0] value);
        // Index each received data-bit position.
        integer bit_index;
        begin
            // Wait for the falling edge that starts the response byte.
            @(negedge tx);
            // Wait half a bit period to sample near the middle of the start bit.
            repeat (CPB/2) @(negedge clk);
            // Abort with error status 1 if the start bit is invalid; case inequality also detects unknown X/Z values.
            if (tx !== 0) $fatal(1, "UART start bit");
            // Collect the eight LSB-first data bits into their original positions.
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                // Wait one whole bit period to reach the next midpoint.
                repeat (CPB) @(negedge clk);
                // Save the observed serial level in the corresponding output bit.
                value[bit_index] = tx;
            end
            // Advance to the stop-bit midpoint after the eighth data bit.
            repeat (CPB) @(negedge clk);
            // Require a high stop bit to verify correct UART framing.
            if (tx !== 1) $fatal(1, "UART stop bit");
        end
    endtask

    // Send the protocol's three-byte image header using the same serial stimulus task.
    task send_header;
        begin
            // First synchronization marker.
            send_byte(8'hA5);
            // Second synchronization marker.
            send_byte(8'h5A);
            // Image-transfer command.
            send_byte(8'h54);
        end
    endtask

    // Send the currently loaded test image exactly as the Python sender would.
    task send_image;
        // Index the 16384 payload bytes.
        integer pixel;
        begin
            // Establish the packet header before any pixel data.
            send_header;
            // Walk every pixel in row-major memory order.
            for (pixel = 0; pixel < 16384; pixel = pixel + 1)
                // Transmit one intensity byte at a time.
                send_byte(image[pixel]);
        end
    endtask

    // Compare the hardware response with the expected result computed by the Python regression.
    task check_reply(input integer expected);
        // Hold the three received eight-bit response fields.
        reg [7:0] header, actual, checksum;
        begin
            // Capture the B5 response header.
            receive_byte(header);
            // Capture the FPGA defect code.
            receive_byte(actual);
            // Capture the XOR checksum.
            receive_byte(checksum);
            // Require the header, low eight bits of the expected code, and header XOR code to match.
            if (header !== 8'hB5 || actual !== expected[7:0] || checksum !== (header ^ actual))
                // Terminate with the filename and all three observed bytes if any field differs.
                $fatal(1, "UART for %0s: got %h %h %h, wanted code %0d",
                       filename, header, actual, checksum, expected);
            // A zero code must illuminate LD0 only; any nonzero code must illuminate LD1 only.
            if (led !== (expected == 0 ? 2'b01 : 2'b10))
                // Flag any unexpected LED pattern as a regression failure.
                $fatal(1, "Incorrect result LEDs");
            // Hierarchical names access the DUT's internal counters in simulation; compare their full 14-bit values.
            if (dut.inspector.missing !== missing[13:0] || dut.inspector.extra !== extra[13:0])
                // Exact counts catch Sobel errors even if the final PASS/FAIL code happens to be correct.
                $fatal(1, "Sobel comparison counts differ for %0s", filename);
        end
    endtask

    // Observe the multiplexed seven-segment display until every required digit has been checked.
    task check_display(input integer expected);
        // Four seven-bit active-low glyphs packed into 28 bits.
        reg [27:0] glyphs;
        // One flag per required digit records which characters were observed.
        reg [3:0] seen;
        // Count elapsed clocks and track the currently enabled digit number.
        integer cycle, digit;
        begin
            // Expected active-low patterns, from left to right.
            // PASS encodings P,A,S,S; each zero lights its corresponding cathode.
            glyphs = expected == 0 ? {7'h0C, 7'h08, 7'h12, 7'h12}
                                   // FAIL encodings F,A,I,L; the lowest seven bits are the rightmost digit.
                                   : {7'h0E, 7'h08, 7'h79, 7'h47};
            // Clear the coverage flags before beginning the scan.
            seen = 0;
            // Allow slightly more than one full 2^18-clock display refresh; stop early once all four flags are set.
            for (cycle = 0; cycle < 262146 && seen != 4'hF; cycle = cycle + 1) begin
                // Sample after the preceding rising edge so registered outputs have settled.
                @(negedge clk);
                // The decimal point and the four unused left-hand digits must always be off (high).
                if (dp !== 1 || an[7:4] !== 4'hF)
                    // Abort if any unused display output is active or unknown.
                    $fatal(1, "Unused digits or decimal point active");
                // Skip clocks when all four used anodes are blank; the driver blanks at digit transitions.
                if (an[3:0] !== 4'hF) begin
                    // Decode the active-low one-digit pattern to get its index.
                    case (an[3:0])
                        // Only bit 0 is low, so select the rightmost character.
                        4'b1110: digit = 0;
                        // Only bit 1 is low, so select the second character from the right.
                        4'b1101: digit = 1;
                        // Only bit 2 is low, so select the third character from the right.
                        4'b1011: digit = 2;
                        // Only bit 3 is low, so select the fourth character from the right.
                        4'b0111: digit = 3;
                        // Reject any other enabled pattern, including multiple digits or unknown bits.
                        default: $fatal(1, "More than one digit active");
                    endcase
                    // Extract the seven expected bits starting at digit*7 and compare every cathode.
                    if (seg !== glyphs[digit*7 +: 7])
                        // Report the digit number if its actual character differs.
                        $fatal(1, "Wrong segments on digit %0d", digit);
                    // Mark this digit as successfully checked.
                    seen[digit] = 1;
                end
            end
            // All four bits must be set by the deadline; otherwise the display did not refresh correctly.
            if (seen !== 4'hF) $fatal(1, "Display did not scan all four digits");
        end
    endtask

    // Model pressing and releasing the board's active-low CPU reset button.
    task reset_board;
        begin
            // Assert reset by driving the input low.
            resetn = 0;
            // Allow ten clocks for synchronization and reset propagation through the control registers.
            repeat (10) @(negedge clk);
            // Require blank LEDs, blank anodes/cathodes and an idle-high UART while reset is held.
            if (led !== 0 || an !== 8'hFF || seg !== 7'h7F || tx !== 1)
                // Stop if reset does not restore the expected board outputs.
                $fatal(1, "Reset did not clear outputs");
            // Release the button by returning the reset line high.
            resetn = 1;
            // Wait another ten clocks for synchronized reset release before sending data.
            repeat (10) @(negedge clk);
        end
    endtask

    // Main one-time simulation sequence; first exercise protocol error recovery, then run the fixture cases.
    initial begin
        // Start each suite from a clean reset state.
        reset_board;
        // Confirm that the board shows no result before any valid image.
        if (led !== 0 || an !== 8'hFF) $fatal(1, "Display should start blank");
        // Start a header for an unsupported command.
        send_byte(8'hA5);
        // Complete the synchronization marker pair.
        send_byte(8'h5A);
        send_byte(8'h52); // Obsolete command must be ignored.
        // Send a valid image header to begin a partial frame after the unsupported command.
        send_header;
        send_byte(8'hAB); // Abandon an incomplete image.
        // Wait beyond the inter-byte timeout so the loader abandons the partial frame.
        repeat (TIMEOUT+1) @(negedge clk);
        send_byte(8'hA5); // Check overlapping header synchronization.

        // Open the manifest generated by run_all_sims.py in read mode; the return value is a file handle.
        manifest = $fopen("cases.txt", "r");
        // Require both a valid handle and one successfully parsed integer giving the number of cases.
        if (!manifest || $fscanf(manifest, "%d", cases) != 1) $fatal(1, "Missing cases");
        // Run each fixture in sequence without resetting between cases.
        for (index = 0; index < cases; index = index + 1) begin
            // Parse the filename, expected code, missing count and extra count; require all four fields.
            if ($fscanf(manifest, "%s %d %d %d", filename, code, missing, extra) != 4)
                // Stop if an incomplete manifest would leave the expected values unreliable.
                $fatal(1, "Incomplete test case");
            // Load the ASCII hexadecimal fixture bytes into the testbench image array.
            $readmemh(filename, image);
            // Deliver the header and all pixels through the real UART receive logic.
            send_image;
            // At this point the final pixel should have started inspection while the old LED result is still visible.
            if (led !== previous_led || !dut.inspecting)
                // Assert both completion handoff and retention of the previous result.
                $fatal(1, "Previous result must stay visible during inspection");
            // Exercise incoming traffic during the first active inspection in each suite.
            if (index == 0) begin
                // A header sent while busy must not enter the loader.
                // Try starting a second frame while the current image is locked.
                send_header;
                // Try writing one payload byte after that header.
                send_byte(8'hFC);
                // The loader must stay in state 0 (HEADER), proving the busy interlock rejected the frame.
                if (dut.loader.state !== 0) $fatal(1, "Accepted input while busy");
            end
            // Check the response framing, code, counts and LEDs.
            check_reply(code);
            // Check the multiplexed PASS or FAIL glyphs for the same result.
            check_display(code);
            // Save this LED pattern as the expected previous result for the next frame.
            previous_led = led;
            // Print the case and validated expected counts as readable regression output.
            $display("%0s: code=%0d missing=%0d extra=%0d", filename, code, missing, extra);
        end
        // Close the manifest because all cases have been processed.
        $fclose(manifest);

        // Resend the last loaded image to test cancellation while inspection is active.
        send_image;
        // Confirm that inspection has actually started before applying reset.
        if (!dut.inspecting) $fatal(1, "Expected active inspection before reset");
        // Abort the scan with the board reset sequence.
        reset_board;
        // Observe for 180000 clocks, longer than the normal 126*126*11-clock inspection.
        repeat (180000) begin
            // Check the outputs on each falling edge after register updates settle.
            @(negedge clk);
            // Ensure the aborted scan never produces a UART response or visible result.
            if (tx !== 1 || led !== 0 || an !== 8'hFF)
                // Any leaked output means reset cancellation failed.
                $fatal(1, "Aborted inspection leaked a result");
        end
        // Retry the same image after reset to verify the design can recover.
        send_image;
        // Require the previous fixture's expected code and exact counts again.
        check_reply(code);
        // Print the suite success summary only after every preceding check has completed.
        $display("PASS: %0d inspections, UART framing and timeout, display, LEDs, and reset/retry", cases);
        // End the simulator normally after the suite passes.
        $finish;
    end

    // Run an independent timeout watchdog concurrently with the main initial block.
    initial begin
        // Wait 180 million ns (180 ms of simulated time), enough for the supplied fixture suites.
        // This limit applies to simulated clock time, independent of the computer's actual runtime.
        #180000000;
        // Terminate with an error if a blocked task or missing UART reply prevents normal completion.
        $fatal(1, "Simulation watchdog expired");
    end
endmodule
