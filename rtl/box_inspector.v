// Scan the interior of the 128 x 128 image and compare one edge at a time.
module box_inspector (
    input  wire        clk, rst, start,
    output reg  [13:0] gray_addr,
    input  wire [7:0]  gray_data,
    output reg         busy, done,
    output reg  [1:0]  result
);
    localparam [10:0] EDGE_THRESHOLD = 160;
    localparam [13:0] MISSING_LIMIT = 96, EXTRA_LIMIT = 96;
    reg [6:0] x, y;
    wire [13:0] center = {y, x};
    reg [3:0] step;
    reg [13:0] missing, extra;

    (* rom_style = "block" *) reg [0:0] reference_rom [0:16383];
    reg reference_edge;
    initial begin
        $readmemh("reference.mem", reference_rom, 0, 16383);
    end
    always @(posedge clk) reference_edge <= reference_rom[center];

    // Step 0 issues the first address. Steps 1-9 consume the preceding
    // address's sample, because gray RAM has a one-clock read latency.
    always @* begin
        case (step)
            0: gray_addr = center - 14'd129;
            1: gray_addr = center - 14'd128;
            2: gray_addr = center - 14'd127;
            3: gray_addr = center - 14'd1;
            5: gray_addr = center + 14'd1;
            6: gray_addr = center + 14'd127;
            7: gray_addr = center + 14'd128;
            8: gray_addr = center + 14'd129;
            default: gray_addr = center;
        endcase
    end

    reg signed [10:0] gx, gy;  // Each gradient is in [-1020, 1020].
    wire signed [10:0] pixel = {3'b000, gray_data};
    wire signed [10:0] double_pixel = pixel <<< 1;
    wire [10:0] abs_gx = gx[10] ? -gx : gx;
    wire [10:0] abs_gy = gy[10] ? -gy : gy;
    wire test_edge = abs_gx + abs_gy >= EDGE_THRESHOLD;
    wire [13:0] next_missing = missing + (reference_edge && !test_edge);
    wire [13:0] next_extra = extra + (!reference_edge && test_edge);

    always @(posedge clk) begin
        done <= 0;
        if (rst) begin
            busy <= 0;
            result <= 0;
        end else if (!busy) begin
            if (start) begin
                busy <= 1;
                x <= 1;
                y <= 1;
                step <= 0;
                missing <= 0;
                extra <= 0;
            end
        end else if (step == 10) begin
            step <= 0;
            missing <= next_missing;
            extra <= next_extra;
            if (x == 126 && y == 126) begin
                result <= {next_extra > EXTRA_LIMIT, next_missing > MISSING_LIMIT};
                busy <= 0;
                done <= 1;
            end else if (x == 126) begin
                x <= 1;
                y <= y + 1'b1;
            end else x <= x + 1'b1;
        end else begin
            step <= step + 1'b1;
            case (step)
                0: begin gx <= 0; gy <= 0; end
                1: begin gx <= gx - pixel; gy <= gy - pixel; end
                2: gy <= gy - double_pixel;
                3: begin gx <= gx + pixel; gy <= gy - pixel; end
                4: gx <= gx - double_pixel;
                6: gx <= gx + double_pixel;
                7: begin gx <= gx - pixel; gy <= gy + pixel; end
                8: gy <= gy + double_pixel;
                9: begin gx <= gx + pixel; gy <= gy + pixel; end
            endcase
        end
    end
endmodule
