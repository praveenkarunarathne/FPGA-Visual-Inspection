// A5 5A 54 followed by 16384 pixels, in row-major order.
// Decode bytes from uart_rx and generate write addresses for ram_gray. A complete image
// pulses frame_done to start inspection. TIMEOUT is in clocks (20 million = 200 ms at 100 MHz).
// The header is three hexadecimal byte values, followed by raw 8-bit intensities. The
// fixed payload length lets the loader find the end of a frame using only its address counter.
module image_loader #(parameter TIMEOUT = 20_000_000) (
    // clk drives the registers, rst aborts input, and blocked prevents writes during inspection and completion.
    input  wire        clk, rst, blocked,
    input  wire [7:0]  rx_data,  // Eight-bit byte from the UART receiver (header or pixel).
    input  wire        rx_valid,  // One-clock indication that rx_data contains a valid new byte.
    // we enables one RAM write; frame_done marks the write of the last pixel.
    output wire        we, frame_done,
    output reg  [13:0] waddr  // 14 bits cover every row-major location in a 128x128 image.
);
    // This packet FSM stays in HEADER until the first marker arrives, then checks the
    // remaining header and counts payload bytes. Completion or a gap timeout returns to HEADER.
    // Four states require two bits. HEADER searches for A5, SYNC expects 5A, COMMAND expects
    // 54 (image command), and PIXELS accepts exactly 16384 raw grayscale bytes.
    localparam HEADER = 2'd0, SYNC = 2'd1, COMMAND = 2'd2, PIXELS = 2'd3;
    reg [1:0] state;  // Flip-flops hold the current protocol state between bytes.
    // Ceiling log2 sizes the gap timer to hold TIMEOUT (25 bits for the default).
    // $clog2 is evaluated for the chosen parameter at elaboration. The timer measures
    // system-clock cycles since the previous valid byte, including the time between UART bits.
    reg [$clog2(TIMEOUT+1)-1:0] idle_cycles;

    // Continuous combinational gate enables a write only for a received pixel in an allowed frame.
    assign we = state == PIXELS && rx_valid && !blocked && !rst;
    // Both we and frame_done are combinational, so the last RAM write and inspection start
    // happen on the same rising edge. The scan reads later, after the full image is stored.
    assign frame_done = we && waddr == 14'd16383;  // The final legal address is 16383 (128*128-1).

    // Nonblocking updates occur together on the rising edge; RAM sees the current address and we.
    always @(posedge clk) begin
        if (rst || blocked) begin  // Reset or backpressure discards any partly received frame.
            state <= HEADER;  // Return to searching for the first header byte.
            idle_cycles <= 0;  // Clear the gap timer when input is discarded.
            // waddr will be initialized when the next valid image command is accepted.
            // Partial image bytes may remain in RAM, but a new complete frame rewrites every address.
        end else if (rx_valid) begin  // Advance protocol only when the receiver presents a whole byte.
            idle_cycles <= 0;  // Any valid byte restarts the inter-byte timeout.
            // Decode the current state to decide how this byte should be interpreted.
            case (state)
                HEADER: if (rx_data == 8'hA5) state <= SYNC;  // A5 is the first synchronization marker.
                SYNC: if (rx_data == 8'h5A) state <= COMMAND;  // 5A completes the two-byte synchronization sequence.
                      else if (rx_data != 8'hA5) state <= HEADER;  // A repeated A5 can begin another header; other bytes cancel it.
                COMMAND: if (rx_data == 8'h54) begin  // 54 selects the image-transfer command.
                    state <= PIXELS;  // The following bytes are pixel payload, with no checksum.
                    waddr <= 0;  // Start storage at top-left pixel address zero.
                end else state <= rx_data == 8'hA5 ? SYNC : HEADER;  // Reuse an unexpected A5 as the start of a new header.
                // Payload bytes can have any value, including the header markers.
                PIXELS: begin
                    waddr <= waddr + 1'b1;  // RAM writes the old address; advance for the next byte (wraps at 16383).
                    if (frame_done) state <= HEADER;  // After the final write, wait for another header.
                end
            endcase
        end else if (state != HEADER) begin  // Only incomplete frames need an inter-byte timeout.
            if (idle_cycles == TIMEOUT-1) state <= HEADER;  // After TIMEOUT clocks without rx_valid, abandon the partial frame.
            else idle_cycles <= idle_cycles + 1'b1;  // Otherwise count one more idle clock.
        end
    end
endmodule
