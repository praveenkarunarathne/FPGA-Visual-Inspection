module seg7_driver (
    input  wire       clk, rst, valid, failed,
    output reg  [6:0] seg_n,
    output reg  [7:0] an_n
);
    // Lit segments, ordered {g,f,e,d,c,b,a}. S uses the glyph for 5.
    localparam [6:0] P = 7'h73, A = 7'h77, S = 7'h6D;
    localparam [6:0] F = 7'h71, I = 7'h06, L = 7'h38;
    reg [17:0] scan;
    wire [1:0] digit = scan[17:16]; // All four digits refresh at about 381 Hz.
    wire [27:0] word_segments = failed ? {F, A, I, L} : {P, A, S, S};

    always @(posedge clk) begin
        if (rst) scan <= 0;
        else scan <= scan + 1'b1;

        // Blank at each transition while the new cathodes settle.
        an_n <= 8'hFF;
        if (rst || !valid) seg_n <= 7'h7F;
        else begin
            seg_n <= ~word_segments[digit*7 +: 7];
            if (scan[15:0] != 0) an_n <= ~(8'd1 << digit);
        end
    end
endmodule
