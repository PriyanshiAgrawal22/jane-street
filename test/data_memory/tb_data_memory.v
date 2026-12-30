`timescale 1ns/1ps

module tb_data_memory;

    reg clk = 0;
    always #10 clk = ~clk;

    reg rst_n = 0;

    reg req_valid = 0;
    wire req_ready;

    reg req_write = 0;
    reg [7:0] req_addr = 0;
    reg [15:0] req_wdata = 0;
    reg [1:0] req_wstrb = 0;

    wire resp_valid;
    reg resp_ready = 0;
    wire [15:0] resp_rdata;

    integer i;

    data_memory dut (
        .clk(clk),
        .rst_n(rst_n),

        .req_valid(req_valid),
        .req_ready(req_ready),
        .req_write(req_write),

        .req_addr(req_addr),
        .req_wdata(req_wdata),
        .req_wstrb(req_wstrb),

        .resp_valid(resp_valid),
        .resp_ready(resp_ready),
        .resp_rdata(resp_rdata)
    );

    task automatic access_memory;

        input wr;
        input [7:0] addr;
        input [15:0] data;
        input [1:0] mask;
        input [15:0] expected;

        begin

            @(negedge clk);

            if (!req_ready)
                $fatal(1, "Memory not ready");

            req_valid = 1;
            req_write = wr;
            req_addr = addr;
            req_wdata = data;
            req_wstrb = mask;

            @(negedge clk);
            req_valid = 0;

            @(negedge clk);

            if (!resp_valid)
                $fatal(1, "Response missing");

            if (!wr && resp_rdata !== expected)
                $fatal(1,
                    "Address %h: expected %h got %h",
                    addr, expected, resp_rdata
                );

            // Check response backpressure
            @(negedge clk);

            if (!resp_valid || req_ready)
                $fatal(1, "Handshake error");

            if (!wr && resp_rdata !== expected)
                $fatal(1, "Response data changed");

            resp_ready = 1;

            @(negedge clk);
            resp_ready = 0;

            if (resp_valid)
                $fatal(1, "Response not cleared");

        end

    endtask

    initial begin

        $dumpfile("data_memory.vcd");
        $dumpvars(0, tb_data_memory);

        repeat (5) @(negedge clk);
        rst_n = 1;

        // Full word write and read
        access_memory(1, 8'd0, 16'hABCD, 2'b11, 0);
        access_memory(0, 8'd0, 0, 0, 16'hABCD);

        // Low-byte update
        access_memory(1, 8'd0, 16'h0012, 2'b01, 0);
        access_memory(0, 8'd0, 0, 0, 16'hAB12);

        // High-byte update
        access_memory(1, 8'd0, 16'h3400, 2'b10, 0);
        access_memory(0, 8'd0, 0, 0, 16'h3412);

        $display("PASS: Byte masking");

        // Write all 256 addresses
        for (i = 0; i < 256; i = i + 1)
            access_memory(
                1, i[7:0],
                16'hA500 | i[7:0],
                2'b11, 0
            );

        // Read all 256 addresses
        for (i = 0; i < 256; i = i + 1)
            access_memory(
                0, i[7:0], 0, 0,
                16'hA500 | i[7:0]
            );

        $display("PASS: All 256 SRAM addresses");
        $display("PASS: Request-response handshake");
        $display("ALL DATA MEMORY TESTS PASSED");

        $finish;

    end

    initial begin
        #1000000;
        $fatal(1, "Simulation timeout");
    end

endmodule