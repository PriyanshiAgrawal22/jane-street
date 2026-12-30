`default_nettype none

module data_memory (
    input wire clk,
    input wire rst_n,

    input wire req_valid,
    output wire req_ready,
    input wire req_write,

    input wire [7:0] req_addr,
    input wire [15:0] req_wdata,
    input wire [1:0] req_wstrb,

    output reg resp_valid,
    input wire resp_ready,
    output reg [15:0] resp_rdata
);

    reg pending;
    reg pending_write;

    wire access_en;
    wire [15:0] memory_rdata;
    wire [15:0] bit_mask;

    assign req_ready =
        rst_n && !pending && !resp_valid;

    assign access_en =
        req_valid && req_ready;

    assign bit_mask = {
        {8{req_wstrb[1]}},
        {8{req_wstrb[0]}}
    };

    // Physical SRAM macro
    RM_IHPSG13_1P_256x16_c2_bm_bist sram (
        .A_CLK(clk),

        .A_MEN(access_en),
        .A_WEN(access_en && req_write),
        .A_REN(access_en && !req_write),

        .A_ADDR(req_addr),
        .A_DIN(req_wdata),
        .A_DOUT(memory_rdata),
        .A_BM(bit_mask),

        .A_DLY(1'b1),

        .A_BIST_CLK(1'b0),
        .A_BIST_EN(1'b0),
        .A_BIST_MEN(1'b0),
        .A_BIST_WEN(1'b0),
        .A_BIST_REN(1'b0),

        .A_BIST_ADDR(8'd0),
        .A_BIST_DIN(16'd0),
        .A_BIST_BM(16'd0)
    );

    // Request-response controller
    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            pending       <= 1'b0;
            pending_write <= 1'b0;

            resp_valid    <= 1'b0;
            resp_rdata    <= 16'd0;

        end else begin

            if (resp_valid && resp_ready)
                resp_valid <= 1'b0;

            if (access_en) begin

                pending <= 1'b1;
                pending_write <= req_write;

            end

            if (pending) begin

                pending <= 1'b0;
                resp_valid <= 1'b1;

                if (pending_write)
                    resp_rdata <= 16'd0;
                else
                    resp_rdata <= memory_rdata;

            end

        end

    end

endmodule

`default_nettype wire