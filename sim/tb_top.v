`timescale 1ns/1ps
module tb_top;
    localparam CPB = 8, TIMEOUT = 800;
    reg clk = 0;
    always #5 clk = ~clk;
    reg resetn = 0, rx = 1;
    wire tx, dp;
    wire [1:0] led;
    wire [6:0] seg;
    wire [7:0] an;

    nexys_top #(.CLKS_PER_BIT(CPB), .TIMEOUT(TIMEOUT)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .UART_TXD_IN(rx), .UART_RXD_OUT(tx),
        .LED(led), .AN(an), .DP(dp),
        .CA(seg[0]), .CB(seg[1]), .CC(seg[2]), .CD(seg[3]),
        .CE(seg[4]), .CF(seg[5]), .CG(seg[6])
    );

    reg [7:0] image [0:16383];
    integer manifest, cases, index, code, missing, extra;
    reg [255:0] filename;
    reg [1:0] previous_led = 0;

    task send_byte(input [7:0] value);
        integer bit_index;
        begin
            rx = 0;
            repeat (CPB) @(negedge clk);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                rx = value[bit_index];
                repeat (CPB) @(negedge clk);
            end
            rx = 1;
            repeat (CPB) @(negedge clk);
        end
    endtask

    task receive_byte(output [7:0] value);
        integer bit_index;
        begin
            @(negedge tx);
            repeat (CPB/2) @(negedge clk);
            if (tx !== 0) $fatal(1, "UART start bit");
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                repeat (CPB) @(negedge clk);
                value[bit_index] = tx;
            end
            repeat (CPB) @(negedge clk);
            if (tx !== 1) $fatal(1, "UART stop bit");
        end
    endtask

    task send_header;
        begin
            send_byte(8'hA5);
            send_byte(8'h5A);
            send_byte(8'h54);
        end
    endtask

    task send_image;
        integer pixel;
        begin
            send_header;
            for (pixel = 0; pixel < 16384; pixel = pixel + 1)
                send_byte(image[pixel]);
        end
    endtask

    task check_reply(input integer expected);
        reg [7:0] header, actual, checksum;
        begin
            receive_byte(header);
            receive_byte(actual);
            receive_byte(checksum);
            if (header !== 8'hB5 || actual !== expected[7:0] || checksum !== (header ^ actual))
                $fatal(1, "UART for %0s: got %h %h %h, wanted code %0d",
                       filename, header, actual, checksum, expected);
            if (led !== (expected == 0 ? 2'b01 : 2'b10))
                $fatal(1, "Incorrect result LEDs");
            if (dut.inspector.missing !== missing[13:0] || dut.inspector.extra !== extra[13:0])
                $fatal(1, "Sobel comparison counts differ for %0s", filename);
        end
    endtask

    task check_display(input integer expected);
        reg [27:0] glyphs;
        reg [3:0] seen;
        integer cycle, digit;
        begin
            // Expected active-low patterns, from left to right.
            glyphs = expected == 0 ? {7'h0C, 7'h08, 7'h12, 7'h12}
                                   : {7'h0E, 7'h08, 7'h79, 7'h47};
            seen = 0;
            for (cycle = 0; cycle < 262146 && seen != 4'hF; cycle = cycle + 1) begin
                @(negedge clk);
                if (dp !== 1 || an[7:4] !== 4'hF)
                    $fatal(1, "Unused digits or decimal point active");
                if (an[3:0] !== 4'hF) begin
                    case (an[3:0])
                        4'b1110: digit = 0;
                        4'b1101: digit = 1;
                        4'b1011: digit = 2;
                        4'b0111: digit = 3;
                        default: $fatal(1, "More than one digit active");
                    endcase
                    if (seg !== glyphs[digit*7 +: 7])
                        $fatal(1, "Wrong segments on digit %0d", digit);
                    seen[digit] = 1;
                end
            end
            if (seen !== 4'hF) $fatal(1, "Display did not scan all four digits");
        end
    endtask

    task reset_board;
        begin
            resetn = 0;
            repeat (10) @(negedge clk);
            if (led !== 0 || an !== 8'hFF || seg !== 7'h7F || tx !== 1)
                $fatal(1, "Reset did not clear outputs");
            resetn = 1;
            repeat (10) @(negedge clk);
        end
    endtask

    initial begin
        reset_board;
        if (led !== 0 || an !== 8'hFF) $fatal(1, "Display should start blank");
        send_byte(8'hA5);
        send_byte(8'h5A);
        send_byte(8'h52); // Obsolete command must be ignored.
        send_header;
        send_byte(8'hAB); // Abandon an incomplete image.
        repeat (TIMEOUT+1) @(negedge clk);
        send_byte(8'hA5); // Check overlapping header synchronization.

        manifest = $fopen("cases.txt", "r");
        if (!manifest || $fscanf(manifest, "%d", cases) != 1) $fatal(1, "Missing cases");
        for (index = 0; index < cases; index = index + 1) begin
            if ($fscanf(manifest, "%s %d %d %d", filename, code, missing, extra) != 4)
                $fatal(1, "Incomplete test case");
            $readmemh(filename, image);
            send_image;
            if (led !== previous_led || !dut.inspecting)
                $fatal(1, "Previous result must stay visible during inspection");
            if (index == 0) begin
                // A header sent while busy must not enter the loader.
                send_header;
                send_byte(8'hFC);
                if (dut.loader.state !== 0) $fatal(1, "Accepted input while busy");
            end
            check_reply(code);
            check_display(code);
            previous_led = led;
            $display("%0s: code=%0d missing=%0d extra=%0d", filename, code, missing, extra);
        end
        $fclose(manifest);

        send_image;
        if (!dut.inspecting) $fatal(1, "Expected active inspection before reset");
        reset_board;
        repeat (180000) begin
            @(negedge clk);
            if (tx !== 1 || led !== 0 || an !== 8'hFF)
                $fatal(1, "Aborted inspection leaked a result");
        end
        send_image;
        check_reply(code);
        $display("PASS: %0d inspections, UART framing and timeout, display, LEDs, and reset/retry", cases);
        $finish;
    end

    initial begin
        #180000000;
        $fatal(1, "Simulation watchdog expired");
    end
endmodule
