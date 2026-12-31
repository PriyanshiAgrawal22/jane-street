`timescale 1ns/1ps
module tb_engine_data_memory;
    reg clk = 0;
    always #10 clk = ~clk;
    reg rst_n = 0;
    reg prog_we = 0;
    reg [7:0] prog_addr = 0;
    reg [15:0] prog_data = 0;
    reg start = 0;
    wire running, done;
    wire timer_start;
    wire [15:0] timer_load_value;
    wire [7:0] gpio_out, gpio_dir;

    protocol_engine dut (
        .host_req_valid(1'b0), .host_req_write(1'b0), .host_req_addr(8'd0), .host_req_wdata(16'd0), .host_req_wstrb(2'd0), .host_resp_ready(1'b1),
        .clk(clk), .rst_n(rst_n),
        .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
        .start(start), .running(running), .done(done),
        .timer_start(timer_start), .timer_load_value(timer_load_value),
        .timer_done(1'b0), .gpio_in(8'd0),
        .gpio_out(gpio_out), .gpio_dir(gpio_dir)
    );

    reg [15:0] program_image [0:15];
    integer i;
    task automatic load_word(input [7:0] address,
                             input [15:0] word);
        begin
            @(negedge clk);
            prog_we = 1;
            prog_addr = address;
            prog_data = word;
            @(negedge clk);
            prog_we = 0;
        end
    endtask

    task automatic execute_program;
        integer cycles;
        begin
            @(negedge clk);
            start = 1;
            @(negedge clk);
            start = 0;
            cycles = 0;
            while (!done && cycles < 500) begin
                @(negedge clk);
                cycles = cycles + 1;
            end
            if (done !== 1'b1 || running !== 1'b0)
                $fatal(1, "Execution failed or timed out");
        end
    endtask

    initial begin
        $dumpfile("test/data_memory/engine_data.vcd");
        $dumpvars(0, tb_engine_data_memory);
        $readmemh("test/data_memory/engine_data.hex", program_image);
        repeat (4) @(negedge clk);
        rst_n = 1;

        for (i = 0; i < 16; i = i + 1)
            load_word(i[7:0], program_image[i]);
        execute_program();
        if (dut.regs[0] !== 8'hEF || dut.regs[1] !== 8'h00 ||
            dut.regs[2] !== 8'hCD || dut.regs[3] !== 8'h5A)
            $fatal(1, "Register mismatch: %h %h %h %h",
                dut.regs[0], dut.regs[1], dut.regs[2], dut.regs[3]);
        $display("PASS: LOAD/STORE, high/low bytes, word addresses 0/255");

        // Reload instructions, preserve data SRAM. Last instruction
        // is a LOAD with no following HALT: it must retire before DONE.
        load_word(0, 16'h3100); // MOV R1, 0
        load_word(1, 16'hE001); // LOAD R0, R1
        execute_program();
        if (dut.regs[0] !== 8'h5A)
            $fatal(1, "Last instruction did not retire");
        $display("PASS: Last-word memory access and data retention");

        // Reserved encoding must stop, not execute the next instruction.
        load_word(0, 16'hE004);
        load_word(1, 16'h30FF);
        execute_program();
        if (dut.regs[0] !== 8'h5A)
            $fatal(1, "Invalid memory encoding executed");
        $display("PASS: Reserved encoding rejected");
        $display("ALL ENGINE DATA MEMORY TESTS PASSED");
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "Global timeout");
    end
endmodule
