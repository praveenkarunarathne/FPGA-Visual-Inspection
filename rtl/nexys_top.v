module nexys_top #(
    parameter CLKS_PER_BIT = 868,    // 100 MHz / 115200 baud
    parameter TIMEOUT = 20_000_000   // 200 ms between received bytes
)(
    input  wire       CLK100MHZ, CPU_RESETN, UART_TXD_IN,
    output wire       UART_RXD_OUT,
    output wire [1:0] LED,
    output wire       CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0] AN
);
    wire clk = CLK100MHZ;
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 2'b11;
    always @(posedge clk) reset_sync <= {reset_sync[0], ~CPU_RESETN};
    wire rst = reset_sync[1];

    wire rx_valid, we, frame_done, inspecting, done, tx_busy;
    wire [7:0] rx_data, gray_data;
    wire [13:0] write_addr, gray_addr;
    wire [1:0] result;
    reg have_result;
    reg [1:0] reply;
    wire blocked = inspecting || done || reply != 0 || tx_busy;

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

    // Three response bytes: B5, reason code, XOR of the preceding bytes.
    wire [7:0] code = {6'b0, result};
    wire send = reply != 0 && !tx_busy;
    wire [7:0] tx_data = reply == 3 ? 8'hB5 : reply == 2 ? code : 8'hB5 ^ code;
    always @(posedge clk) begin
        if (rst) begin
            have_result <= 0;
            reply <= 0;
        end else if (done) begin
            have_result <= 1;
            reply <= 3;
        end else if (send) reply <= reply - 1'b1;
    end
    uart_tx #(CLKS_PER_BIT) tx (
        .clk(clk), .rst(rst), .start(send), .data(tx_data), .tx(UART_RXD_OUT), .busy(tx_busy)
    );

    wire failed = |result;
    assign LED = {have_result && failed, have_result && !failed};
    assign DP = 1'b1;
    seg7_driver display (
        .clk(clk), .rst(rst), .valid(have_result), .failed(failed),
        .seg_n({CG, CF, CE, CD, CC, CB, CA}), .an_n(AN)
    );
endmodule
