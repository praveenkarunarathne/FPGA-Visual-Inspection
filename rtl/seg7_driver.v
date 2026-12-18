// Shows the inspector's last PASS or FAIL on four right-hand digits by rapidly switching
// their shared seven cathodes and individual anodes. The eye perceives a continuous word.
// Each digit has seven independently controlled LED bars. Because the cathodes are
// shared across the board, only one digit is enabled at a time to show different letters.
// Active-low means a zero enables a segment or digit, and a one switches it off.
module seg7_driver (
    // clk times the scan; rst clears it; valid enables a completed result; failed selects the word.
    input  wire       clk, rst, valid, failed,
    output reg  [6:0] seg_n,  // Seven active-low cathode outputs, ordered g through a.
    output reg  [7:0] an_n  // Eight active-low anode enables, one for each board digit.
);
    // Lit segments, ordered {g,f,e,d,c,b,a}. S uses the glyph for 5.
    // The constants use 1 for a lit segment: P lights a,b,e,f,g; A lights a,b,c,e,f,g;
    // S lights a,c,d,f,g (same shape as 5).
    localparam [6:0] P = 7'h73, A = 7'h77, S = 7'h6D;
    // F lights a,e,f,g; I uses b,c like 1; L lights d,e,f. These approximate letters using bars.
    localparam [6:0] F = 7'h71, I = 7'h06, L = 7'h38;
    // 18 bits count 0-262143 and wrap naturally, so no divider hardware is needed.
    reg [17:0] scan;
    // The upper two bits select digits 0-3, each for 65536 clocks
    // (0.655 ms at 100 MHz).
    wire [1:0] digit = scan[17:16]; // All four digits refresh at about 381 Hz.
    // The lower 16 bits measure time within one digit slot. A full scan is 2.62 ms,
    // giving a sufficiently fast refresh for the four characters to appear continuously lit.
    // Multiplexer selects four packed 7-bit glyphs (28 bits total). The rightmost letter
    // occupies the lowest seven bits, matching digit zero; failed changes the chosen word.
    wire [27:0] word_segments = failed ? {F, A, I, L} : {P, A, S, S};

    // Register cathode and anode outputs together on each rising clock edge.
    // Because the assignments are nonblocking, both outputs use the same pre-edge digit.
    always @(posedge clk) begin
        if (rst) scan <= 0;  // Restart refresh phase on active-high reset.
        else scan <= scan + 1'b1;  // Otherwise count continuously, wrapping after 2^18 clocks.

        // Blank at each transition while the new cathodes settle.
        an_n <= 8'hFF;  // Default all eight anodes high (off) at each clock.
        if (rst || !valid) seg_n <= 7'h7F;  // Blank all cathodes if reset or no completed result.
        else begin  // Enable text only after a result is available.
            // Indexed part select takes seven bits starting at digit*7. Bitwise NOT converts the
            // lit-segment glyph into the board's active-low cathodes.
            seg_n <= ~word_segments[digit*7 +: 7];
            // Skip enabling an anode on the first clock of each digit to avoid showing the old glyph.
            // The default an_n assignment remains in effect during that blanking clock.
            // Shift a single 1 to the chosen digit, then invert it; unused anodes 4-7 stay high/off.
            if (scan[15:0] != 0) an_n <= ~(8'd1 << digit);
        end
    end
endmodule
