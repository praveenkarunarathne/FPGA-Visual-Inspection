// uart_tx.v - sends one byte (8N1) to the PC.
module uart_tx #(parameter CLKS_PER_BIT = 868) (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,       // 1-clock pulse: send 'data'
    input  wire [7:0] data,
    output reg        tx,          // serial line to the USB-UART chip
    output wire       busy
);
    reg [9:0]  sh;                 // {stop, data[7:0], start}
    reg [3:0]  n;                  // bits left
    reg [15:0] cnt;
    assign busy = (n != 0);
    always @(posedge clk) begin
        if (rst) begin
            tx <= 1'b1; n <= 0; cnt <= 0; sh <= 10'h3FF;
        end else if (n == 0) begin
            tx <= 1'b1;
            if (start) begin sh <= {1'b1, data, 1'b0}; n <= 10; cnt <= 0; end
        end else begin
            tx <= sh[0];
            if (cnt == CLKS_PER_BIT - 1) begin
                cnt <= 0; sh <= {1'b1, sh[9:1]}; n <= n - 1;
            end else cnt <= cnt + 1;
        end
    end
endmodule
