`timescale 1ns/1ps
`default_nettype none

module tb_instruction_memory;

    reg clk;
    reg rst_n;

    reg wr_req;
    reg [7:0] wr_addr;
    reg [15:0] wr_data;

    reg rd_req;
    reg [7:0] rd_addr;

    wire [15:0] rd_data;
    wire rd_valid;

    instruction_memory dut (
        .clk(clk),
        .rst_n(rst_n),

        .wr_req(wr_req),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .rd_req(rd_req),
        .rd_addr(rd_addr),
        .rd_data(rd_data),
        .rd_valid(rd_valid)
    );

    initial begin
        $dumpfile("instruction_memory.fst");
        $dumpvars(0, tb_instruction_memory);
    end

endmodule

`default_nettype wire