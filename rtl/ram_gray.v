// ram_gray.v - 16384 x 8 bit image memory (Vivado infers Block RAM).
module ram_gray (
    input  wire        clk,  // Both ports share the system clock.
    input  wire        we,  // Active-high write enable from the image loader.
    input  wire [13:0] waddr,
    input  wire [7:0]  wdata,  // One grayscale byte from the UART receiver.
    input  wire [13:0] raddr,  // 14-bit neighborhood address from the inspector.
    output reg  [7:0]  rdata
);
    reg [7:0] mem [0:16383];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
