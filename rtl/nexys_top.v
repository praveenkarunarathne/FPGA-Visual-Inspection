// Board-level integration: receive a photo through USB-UART, store it, inspect its edges,
// and show the result on LEDs and the seven-segment display.
// The USB-UART bridge delivers one serial bit at a time from the laptop. The bridge
// and FPGA agree on the bit period so the receiver can sample bits without a shared UART clock.
module nexys_top #(
    // Integer clocks per UART bit for the receiver. Simulation can override this parameter.
    parameter CLKS_PER_BIT = 868,    // 100 MHz / 115200 baud
    // Inter-byte timeout for incomplete images, in system clock cycles.
    parameter TIMEOUT = 20_000_000   // 200 ms between received bytes
)(
    // CLK100MHZ is the board oscillator; CPU_RESETN is the active-low reset pushbutton;
    // UART_TXD_IN carries serial bits transmitted by the laptop.
    input  wire       CLK100MHZ, CPU_RESETN, UART_TXD_IN,
    output wire [1:0] LED,  // LED[0] indicates PASS; LED[1] indicates FAIL.
    // CA through CG are active-low segment cathodes a-g; DP is the decimal point.
    output wire       CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0] AN  // Eight active-low digit anodes; AN[0] is the rightmost digit.
);
    wire clk = CLK100MHZ;  // Use the board's 100 MHz clock directly for all modules.
    // Two reset synchronization flip-flops start at 11 to hold the design in reset on power-up.
    // ASYNC_REG marks the stages for Vivado synchronizer placement.
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 2'b11;
    // Invert the active-low button and shift through both stages to reduce metastability risk.
    // The nonblocking update makes each stage capture its old input at the rising edge.
    always @(posedge clk) reset_sync <= {reset_sync[0], ~CPU_RESETN};
    wire rst = reset_sync[1];  // Distribute the synchronized active-high reset to all control modules.

    // One-bit connections: rx_valid marks a byte, we enables RAM writes, frame_done starts scan,
    // inspecting indicates the scan is active and done marks completion.
    wire rx_valid, we, frame_done, inspecting, done;
    wire [7:0] rx_data, gray_data;  // UART pixel/command byte and grayscale RAM-read byte.
    wire [13:0] write_addr, gray_addr;  // 14-bit write and read addresses for the 16384-pixel image.
    wire [1:0] result;  // Two defect flags from the inspector (extra, missing).
    reg have_result;  // Stored flag keeps outputs blank until the first completed scan.
    // Prevent image overwrites during the scan and its one-clock completion handoff.
    wire blocked = inspecting || done;

    // Each named port mapping .port(signal) connects the child module's port to this
    // module's signal, so the instantiated circuits operate in parallel on the same clock.
    // Instantiate the UART receiver with the board's bit timing.
    uart_rx #(CLKS_PER_BIT) rx (
        // clk/rst share board timing and reset; rx connects the laptop's serial line; data carries
        // decoded bytes; valid identifies the clock when the loader can accept each byte.
        .clk(clk), .rst(rst), .rx(UART_TXD_IN), .data(rx_data), .valid(rx_valid)
    );
    // Instantiate the frame parser with the configured gap timeout.
    image_loader #(TIMEOUT) loader (
        // clk/rst control loader state; blocked gates input; rx_data supplies the decoded byte.
        .clk(clk), .rst(rst), .blocked(blocked), .rx_data(rx_data),
        // rx_valid qualifies bytes; we and waddr control image RAM; frame_done starts inspection.
        .rx_valid(rx_valid), .we(we), .waddr(write_addr), .frame_done(frame_done)
    );
    // Instantiate the 16 KiB grayscale memory shared by loader and inspector.
    ram_gray image_ram (
        // clk times access; we and waddr select writes; wdata comes directly from the received byte.
        .clk(clk), .we(we), .waddr(write_addr), .wdata(rx_data),
        // raddr is the inspector's requested pixel; rdata delivers the registered pixel after a clock.
        .raddr(gray_addr), .rdata(gray_data)
    );
    // Instantiate the Sobel engine and fixed reference comparison.
    box_inspector inspector (
        // clk/rst control the scan; start is the final pixel write pulse; gray_addr requests samples.
        .clk(clk), .rst(rst), .start(frame_done), .gray_addr(gray_addr),
        // gray_data returns the RAM sample; busy blocks new images; done signals completion;
        // result carries the stored missing/extra defect flags.
        .gray_data(gray_data), .busy(inspecting), .done(done), .result(result)
    );

    // Store the result-valid flag on a rising clock edge. It stays set between inspections.
    always @(posedge clk) begin
        if (rst) have_result <= 0;  // Blank the displayed result until a new inspection completes.
        else if (done) have_result <= 1;  // Enable LEDs and display once the inspector has finished.
    end

    wire failed = |result;  // Reduction OR sets failed if either defect flag is one.
    assign LED = {have_result && failed, have_result && !failed};  // Concatenation assigns FAIL to LD1 and PASS to LD0, gated by result validity.
    assign DP = 1'b1;  // High turns off the active-low decimal point.
    // Instantiate the driver that multiplexes four digits to show the latest result.
    seg7_driver display (
        // clk sets refresh timing; rst blanks the display and resets scan;
        // valid enables text; failed selects FAIL/PASS.
        .clk(clk), .rst(rst), .valid(have_result), .failed(failed),
        // The seven-bit bus maps bit 6 to g and bit 0 to a; an_n drives the eight active-low anodes.
        .seg_n({CG, CF, CE, CD, CC, CB, CA}), .an_n(AN)
    );
endmodule
