// uart_rx.v - receives one byte (8N1, LSB first) from the PC.
// CLKS_PER_BIT = clock frequency / baud rate  (100 MHz / 115200 = 868)
// Converts asynchronous USB-UART serial bits into a byte for the loader, using 8 data bits,
// no parity and one stop bit. The integer bit period approximates 8.68 microseconds at 100 MHz.
// A 100 MHz clock has a 10 ns period, and the receiver counts 868 of these periods per
// UART bit. Sampling in the middle tolerates small timing differences between the two devices.
module uart_rx #(parameter CLKS_PER_BIT = 868) (
    input  wire       clk,  // FPGA clock, much faster than the serial bit rate.
    input  wire       rst,  // Active-high synchronous reset.
    input  wire       rx,          // serial line from the USB-UART chip (idle = 1)
    output reg  [7:0] data,        // received byte
    output reg        valid        // 1-clock pulse when 'data' is new
);
    // Receiver FSM: IDLE looks for a low start; START checks its midpoint; DATA samples
    // eight bits least significant bit first; STOP validates the high stop bit before returning to IDLE.
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
    reg [1:0]  state;  // Two bits encode the four receiver states.
    reg [15:0] cnt;  // 16-bit timer holds 0-65535, enough for 868 clocks per bit.
    // A bit interval counts 0 through CLKS_PER_BIT-1, giving exactly CLKS_PER_BIT clocks.
    reg [2:0]  bitn;  // Three bits index the eight data positions (0-7).
    // The asynchronous input may change near a clock edge. Two cascaded flip-flops reduce
    // the risk of metastability spreading; ASYNC_REG tells Vivado these are synchronizer stages.
    (* ASYNC_REG = "TRUE" *) reg rx_s1, rx_s2;                       // 2-flip-flop synchronizer (rx is asynchronous)
    // Nonblocking assignments make stage 2 take the previous stage 1 value on each rising edge.
    always @(posedge clk) begin rx_s1 <= rx; rx_s2 <= rx_s1; end

    // Receiver state, timer and byte storage update together on each rising edge.
    // The loader sees valid and the completed data byte at the following clock edge.
    always @(posedge clk) begin
        valid <= 1'b0;  // Default low; a good stop bit overrides this for one clock.
        if (rst) begin  // Reset takes priority over any partially received byte.
            state <= IDLE; cnt <= 0; bitn <= 0; data <= 0;  // Clear state, timing, bit position and data to start fresh.
        end else case (state)  // Select actions according to the current state.
            IDLE:  if (rx_s2 == 1'b0) begin state <= START; cnt <= 0; end  // Detect the idle-high line going low and start timing.
            // Wait half a bit to sample near its center, away from transitions.
            // Dividing the bit-period parameter by two gives 434 clocks at the board setting.
            START: if (cnt == CLKS_PER_BIT/2 - 1) begin      // middle of start bit
                       cnt <= 0;  // Restart the timer for the next bit interval.
                       // Only a sustained low start is accepted; short glitches return to IDLE.
                       state <= (rx_s2 == 1'b0) ? DATA : IDLE; // glitch -> ignore
                       bitn <= 0;  // The first payload sample belongs to bit zero.
                   end else cnt <= cnt + 1;  // Count clocks until the start midpoint.
            // After a full bit interval, sample the next data-bit midpoint.
            DATA:  if (cnt == CLKS_PER_BIT - 1) begin        // middle of each data bit
                       cnt <= 0;  // Reset timing for the following bit.
                       // Shift previous samples right one position and insert the latest bit at bit 7.
                       // After eight samples, the first received bit has moved to bit 0.
                       data <= {rx_s2, data[7:1]};            // LSB arrives first
                       if (bitn == 7) state <= STOP; else bitn <= bitn + 1;  // After bit seven, expect the stop bit; otherwise advance the index.
                   end else cnt <= cnt + 1;  // Wait the remaining clocks in this data bit.
            STOP:  if (cnt == CLKS_PER_BIT - 1) begin  // Sample the stop bit one bit period after the last data bit.
                       cnt <= 0; state <= IDLE;  // Reset timing and return to waiting for another start.
                       // A high stop asserts valid. A low stop discards the byte by keeping valid low.
                       valid <= rx_s2;                        // good stop bit -> byte is valid
                   end else cnt <= cnt + 1;  // Continue counting toward the stop midpoint.
        endcase
    end
endmodule
