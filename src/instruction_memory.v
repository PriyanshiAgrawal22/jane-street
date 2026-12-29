`default_nettype none

module instruction_memory (
    input  wire        clk,
    input  wire        rst_n,

    // Write interface
    input  wire        wr_req,
    input  wire [7:0]  wr_addr,
    input  wire [15:0] wr_data,

    // Read interface
    input  wire        rd_req,
    input  wire [7:0]  rd_addr,
    output wire [15:0] rd_data,
    output reg         rd_valid
);

    wire write_enable;
    wire read_enable;
    wire memory_enable;
    wire [7:0] memory_addr;

    // Reject simultaneous read and write requests
    assign write_enable = rst_n && wr_req && !rd_req;
    assign read_enable  = rst_n && rd_req && !wr_req;

    assign memory_enable = write_enable | read_enable;

    assign memory_addr = write_enable
                       ? wr_addr
                       : rd_addr;

    // Read response indicator
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rd_valid <= 1'b0;
        else
            rd_valid <= read_enable;
    end

    // Existing IHP SRAM macro
    RM_IHPSG13_1P_256x16_c2_bm_bist sram (
        .A_CLK       (clk),
        .A_MEN       (memory_enable),
        .A_WEN       (write_enable),
        .A_REN       (read_enable),

        .A_ADDR      (memory_addr),
        .A_DIN       (wr_data),
        .A_DOUT      (rd_data),

        .A_DLY       (1'b1),
        .A_BM        (16'hFFFF),

        .A_BIST_CLK  (1'b0),
        .A_BIST_EN   (1'b0),
        .A_BIST_MEN  (1'b0),
        .A_BIST_WEN  (1'b0),
        .A_BIST_REN  (1'b0),
        .A_BIST_ADDR (8'd0),
        .A_BIST_DIN  (16'd0),
        .A_BIST_BM   (16'd0)
    );

endmodule

`default_nettype wire