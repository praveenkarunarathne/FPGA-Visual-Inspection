// uart_rx.v - receives one byte (8N1, LSB first) from the PC.
// CLKS_PER_BIT = clock frequency / baud rate  (100 MHz / 115200 = 868)
module uart_rx #(parameter CLKS_PER_BIT = 868) (
    input  wire       clk,
    input  wire       rst,
    input  wire       rx,          // serial line from the USB-UART chip (idle = 1)
    output reg  [7:0] data,        // received byte
    output reg        valid        // 1-clock pulse when 'data' is new
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
    reg [1:0]  state;
    reg [15:0] cnt;
    reg [2:0]  bitn;
    (* ASYNC_REG = "TRUE" *) reg rx_s1, rx_s2;                       // 2-flip-flop synchronizer (rx is asynchronous)
    always @(posedge clk) begin rx_s1 <= rx; rx_s2 <= rx_s1; end

    always @(posedge clk) begin
        valid <= 1'b0;
        if (rst) begin
            state <= IDLE; cnt <= 0; bitn <= 0; data <= 0;
        end else case (state)
            IDLE:  if (rx_s2 == 1'b0) begin state <= START; cnt <= 0; end
            START: if (cnt == CLKS_PER_BIT/2 - 1) begin      // middle of start bit
                       cnt <= 0;
                       state <= (rx_s2 == 1'b0) ? DATA : IDLE; // glitch -> ignore
                       bitn <= 0;
                   end else cnt <= cnt + 1;
            DATA:  if (cnt == CLKS_PER_BIT - 1) begin        // middle of each data bit
                       cnt <= 0;
                       data <= {rx_s2, data[7:1]};            // LSB arrives first
                       if (bitn == 7) state <= STOP; else bitn <= bitn + 1;
                   end else cnt <= cnt + 1;
            STOP:  if (cnt == CLKS_PER_BIT - 1) begin
                       cnt <= 0; state <= IDLE;
                       valid <= rx_s2;                        // good stop bit -> byte is valid
                   end else cnt <= cnt + 1;
        endcase
    end
endmodule
