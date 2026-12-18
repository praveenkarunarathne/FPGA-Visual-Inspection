// uart_tx.v - sends one byte (8N1) to the PC.
// Serializes the top level's reply byte using idle high, one low start, eight LSB-first data
// bits, and one high stop. 868 clocks at 100 MHz gives approximately 115200 baud.
// A complete byte occupies ten UART bit intervals on the wire, about 86.8 microseconds
// at the board setting. The top-level reply controller waits for busy to drop between bytes.
module uart_tx #(parameter CLKS_PER_BIT = 868) (
    input  wire       clk,  // System clock controls all output timing.
    input  wire       rst,  // Active-high reset aborts a transfer and restores idle.
    input  wire       start,       // 1-clock pulse: send 'data'
    input  wire [7:0] data,  // Parallel byte from the reply multiplexer.
    output reg        tx,          // serial line to the USB-UART chip
    output wire       busy  // Handshake tells the caller to wait while a frame is active.
);
    // Ten-bit shift register holds the complete UART frame, with the start at bit zero.
    reg [9:0]  sh;                 // {stop, data[7:0], start}
    // The count acts as the transmit FSM: idle accepts start, active drives bits until
    // the final stop interval ends, then returns to idle.
    // Four bits can represent 0-10 remaining bits. Zero means IDLE; nonzero means sending.
    reg [3:0]  n;                  // bits left
    reg [15:0] cnt;  // 16 bits hold the timing count up to 65535 (868 needed).
    // The caller uses busy to avoid replacing the shift register mid-frame.
    assign busy = (n != 0);  // Continuous busy signal follows the remaining bit count.
    // On each rising edge, nonblocking assignments update the timing and shift registers together.
    always @(posedge clk) begin
        if (rst) begin  // Reset has priority over transmission.
            tx <= 1'b1; n <= 0; cnt <= 0; sh <= 10'h3FF;  // Idle high, no bits pending, timer cleared, shift register all ones.
        end else if (n == 0) begin  // IDLE waits for a request while no bits remain.
            tx <= 1'b1;  // Keep the physical line high between frames.
            // Accept start only while idle. Pack stop, data and low start into sh, load ten bits
            // and restart the timer. The first bit is driven on the following clock.
            // Concatenation places data at bits 8:1, so right shifts send data bit 0 first.
            if (start) begin sh <= {1'b1, data, 1'b0}; n <= 10; cnt <= 0; end
        end else begin  // An active frame transmits one serial bit at a time.
            tx <= sh[0];  // Drive the least significant bit of the shift register.
            if (cnt == CLKS_PER_BIT - 1) begin  // After a full bit period, move to the next bit.
                // Reset timing, shift right with a high fill bit, and decrement the remaining count.
                // When the stop bit finishes, n reaches zero and busy drops for the next byte.
                cnt <= 0; sh <= {1'b1, sh[9:1]}; n <= n - 1;
            end else cnt <= cnt + 1;  // Otherwise hold the current bit for another clock.
        end
    end
endmodule
