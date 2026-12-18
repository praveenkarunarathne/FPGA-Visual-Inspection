// A5 5A 54 followed by 16384 pixels, in row-major order.
module image_loader #(parameter TIMEOUT = 20_000_000) (
    input  wire        clk, rst, blocked,
    input  wire [7:0]  rx_data,
    input  wire        rx_valid,
    output wire        we, frame_done,
    output reg  [13:0] waddr
);
    localparam HEADER = 2'd0, SYNC = 2'd1, COMMAND = 2'd2, PIXELS = 2'd3;
    reg [1:0] state;
    reg [$clog2(TIMEOUT+1)-1:0] idle_cycles;

    assign we = state == PIXELS && rx_valid && !blocked && !rst;
    assign frame_done = we && waddr == 14'd16383;  // The final legal address is 16383 (128*128-1).

    always @(posedge clk) begin
        if (rst || blocked) begin
            state <= HEADER;  // Return to searching for the first header byte.
            idle_cycles <= 0;  // Clear the gap timer when input is discarded.
        end else if (rx_valid) begin
            idle_cycles <= 0;  // Any valid byte restarts the inter-byte timeout.
            case (state)
                HEADER: if (rx_data == 8'hA5) state <= SYNC;  // A5 is the first synchronization marker.
                SYNC: if (rx_data == 8'h5A) state <= COMMAND;
                      else if (rx_data != 8'hA5) state <= HEADER;
                COMMAND: if (rx_data == 8'h54) begin  // 54 selects the image-transfer command.
                    state <= PIXELS;
                    waddr <= 0;  // Start storage at top-left pixel address zero.
                end else state <= rx_data == 8'hA5 ? SYNC : HEADER;
                PIXELS: begin
                    waddr <= waddr + 1'b1;
                    if (frame_done) state <= HEADER;  // After the final write, wait for another header.
                end
            endcase
        end else if (state != HEADER) begin  // Only incomplete frames need an inter-byte timeout.
            if (idle_cycles == TIMEOUT-1) state <= HEADER;
            else idle_cycles <= idle_cycles + 1'b1;  // Otherwise count one more idle clock.
        end
    end
endmodule
