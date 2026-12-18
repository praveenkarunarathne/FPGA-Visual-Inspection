// ram_gray.v - 16384 x 8 bit image memory (Vivado infers Block RAM).
// Port W: written by the UART image loader.  Port R: read by the inspector (1 clock latency).
// This module connects the loader's write port to the inspector's independent read port.
module ram_gray (
    input  wire        clk,  // Both ports share the system clock.
    input  wire        we,  // Active-high write enable from the image loader.
    input  wire [13:0] waddr,  // 14-bit address selects one of 16384 pixels for writing.
    input  wire [7:0]  wdata,  // One grayscale byte from the UART receiver.
    input  wire [13:0] raddr,  // 14-bit neighborhood address from the inspector.
    output reg  [7:0]  rdata  // Registered grayscale output, available after the next rising edge.
);
    // An array of 16384 eight-bit words stores a 16 KiB image. Incoming pixels overwrite it per frame.
    reg [7:0] mem [0:16383];
    // Synchronous read and write behavior allows Vivado to infer dedicated FPGA block RAM.
    // Nonblocking assignments update the memory and output register after the rising edge.
    // The inspector consumes rdata on a later rising edge. No reset is needed for the array
    // because a complete frame overwrites all locations before inspection begins.
    // In simulation the read expression uses the old memory value at the clock edge,
    // even if the same location is being written on that edge. Inspection begins after
    // loading finishes, so the scan does not depend on simultaneous read/write behavior.
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;  // Write the received byte to pixel memory only when enabled.
        rdata <= mem[raddr];  // Capture the addressed sample every clock, giving one-clock read latency.
    end
endmodule
