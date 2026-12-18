// Shows the inspector's last PASS or FAIL on four right-hand digits by rapidly switching
module seg7_driver (
    input  wire       clk, rst, valid, failed,
    output reg  [6:0] seg_n,
    output reg  [7:0] an_n
);
    localparam [6:0] P = 7'h73, A = 7'h77, S = 7'h6D;
    localparam [6:0] F = 7'h71, I = 7'h06, L = 7'h38;
    reg [17:0] scan;
    wire [1:0] digit = scan[17:16]; // All four digits refresh at about 381 Hz.
    wire [27:0] word_segments = failed ? {F, A, I, L} : {P, A, S, S};

    always @(posedge clk) begin
        if (rst) scan <= 0;  // Restart refresh phase on active-high reset.
        else scan <= scan + 1'b1;

        an_n <= 8'hFF;  // Default all eight anodes high (off) at each clock.
        if (rst || !valid) seg_n <= 7'h7F;
        else begin  // Enable text only after a result is available.
            seg_n <= ~word_segments[digit*7 +: 7];
            if (scan[15:0] != 0) an_n <= ~(8'd1 << digit);
        end
    end
endmodule
