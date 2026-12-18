// Board-level integration: receive a photo through USB-UART, store it, inspect its edges,
module nexys_top #(
    parameter CLKS_PER_BIT = 868,    // 100 MHz / 115200 baud
    parameter TIMEOUT = 20_000_000   // 200 ms between received bytes
)(
    input  wire       CLK100MHZ, CPU_RESETN, UART_TXD_IN,
    output wire [1:0] LED,  // LED[0] indicates PASS; LED[1] indicates FAIL.
    output wire       CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0] AN
);
    wire clk = CLK100MHZ;
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 2'b11;
    always @(posedge clk) reset_sync <= {reset_sync[0], ~CPU_RESETN};
    wire rst = reset_sync[1];

    wire rx_valid, we, frame_done, inspecting, done;
    wire [7:0] rx_data, gray_data;
    wire [13:0] write_addr, gray_addr;
    wire [1:0] result;
    reg have_result;
    wire blocked = inspecting || done;

    uart_rx #(CLKS_PER_BIT) rx (
        .clk(clk), .rst(rst), .rx(UART_TXD_IN), .data(rx_data), .valid(rx_valid)
    );
    image_loader #(TIMEOUT) loader (
        .clk(clk), .rst(rst), .blocked(blocked), .rx_data(rx_data),
        .rx_valid(rx_valid), .we(we), .waddr(write_addr), .frame_done(frame_done)
    );
    ram_gray image_ram (
        .clk(clk), .we(we), .waddr(write_addr), .wdata(rx_data),
        .raddr(gray_addr), .rdata(gray_data)
    );
    box_inspector inspector (
        .clk(clk), .rst(rst), .start(frame_done), .gray_addr(gray_addr),
        .gray_data(gray_data), .busy(inspecting), .done(done), .result(result)
    );

    always @(posedge clk) begin
        if (rst) have_result <= 0;
        else if (done) have_result <= 1;
    end

    wire failed = |result;
    assign LED = {have_result && failed, have_result && !failed};
    assign DP = 1'b1;  // High turns off the active-low decimal point.
    seg7_driver display (
        .clk(clk), .rst(rst), .valid(have_result), .failed(failed),
        .seg_n({CG, CF, CE, CD, CC, CB, CA}), .an_n(AN)
    );
endmodule
