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
    assign frame_done = we && waddr == 14'd16383;

    always @(posedge clk) begin
        if (rst || blocked) begin
            state <= HEADER;
            idle_cycles <= 0;
        end else if (rx_valid) begin
            idle_cycles <= 0;
            case (state)
                HEADER: if (rx_data == 8'hA5) state <= SYNC;
                SYNC: if (rx_data == 8'h5A) state <= COMMAND;
                      else if (rx_data != 8'hA5) state <= HEADER;
                COMMAND: if (rx_data == 8'h54) begin
                    state <= PIXELS;
                    waddr <= 0;
                end else state <= rx_data == 8'hA5 ? SYNC : HEADER;
                PIXELS: begin
                    waddr <= waddr + 1'b1;
                    if (frame_done) state <= HEADER;
                end
            endcase
        end else if (state != HEADER) begin
            if (idle_cycles == TIMEOUT-1) state <= HEADER;
            else idle_cycles <= idle_cycles + 1'b1;
        end
    end
endmodule
