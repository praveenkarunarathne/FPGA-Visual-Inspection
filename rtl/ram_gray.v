// ram_gray.v - 16384 x 8 bit image memory (Vivado infers Block RAM).
// Port W: written by the UART image loader.  Port R: read by the inspector (1 clock latency).
module ram_gray (
    input  wire        clk,
    input  wire        we,
    input  wire [13:0] waddr,
    input  wire [7:0]  wdata,
    input  wire [13:0] raddr,
    output reg  [7:0]  rdata
);
    reg [7:0] mem [0:16383];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
