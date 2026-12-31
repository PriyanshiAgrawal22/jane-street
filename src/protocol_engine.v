`default_nettype none
`include "isa.vh"

module protocol_engine (
    input wire host_req_valid,
    output wire host_req_ready,
    input wire host_req_write,
    input wire [7:0] host_req_addr,
    input wire [15:0] host_req_wdata,
    input wire [1:0] host_req_wstrb,
    output wire host_resp_valid,
    input wire host_resp_ready,
    output wire [15:0] host_resp_rdata,
    input  wire        clk,
    input  wire        rst_n,

    // Program loading
    input  wire        prog_we,
    input  wire [7:0]  prog_addr,
    input  wire [15:0] prog_data,

    // Execution control
    input  wire        start,
    output reg         running,
    output reg         done,

    // Timer
    output reg         timer_start,
    output reg  [15:0] timer_load_value,
    input  wire        timer_done,

    // GPIO
    input  wire [7:0]  gpio_in,
    output reg  [7:0]  gpio_out,
    output reg  [7:0]  gpio_dir
);

    // Instruction memory
    // Number of contiguous initialized instruction words (0..256).
    reg [8:0] program_words;

    // Register bank
    reg [7:0] regs [0:3];

    reg [7:0] pc;
    reg wait_active;
    reg mem_active;
    reg mem_pending_write;
    reg mem_pending_high;
    reg [1:0] mem_pending_reg;

    // =========================================
    // INSTRUCTION FETCH AND DECODE
    // =========================================

    wire [15:0] instruction;
    wire [3:0] opcode;
    wire [3:0] operand;
    wire [7:0] immediate;

    // Synchronous SRAM output is the instruction for the current PC.
    wire instruction_valid;
    wire write_req;
    wire fetch_req;
    wire [7:0] fetch_addr;
    reg [8:0] next_pc;
    reg continue_instruction;
    wire [8:0] write_addr_ext = {1'b0, prog_addr};

    // Programs are loaded contiguously from address zero.
    // A write to zero starts a new image and invalidates its old tail.
    assign write_req = rst_n && prog_we && !running && !start &&
                       ((prog_addr == 8'd0) ||
                        (write_addr_ext <= program_words));

    assign opcode    = instruction[15:12];
    assign operand   = instruction[11:8];
    assign immediate = instruction[7:0];

    // =========================================
    // SHARED REGISTER READ PORTS
    // =========================================

    wire [7:0] reg_a;
    wire [7:0] reg_b;

    assign reg_a = regs[operand[1:0]];
    
assign reg_b = regs[immediate[1:0]];

    // Data SRAM: operand[3]=write, operand[2]=high byte,
    // operand[1:0]=data register, immediate[1:0]=address register.
    // immediate[7:2] are reserved and must be zero.
    wire mem_encoding_valid = (opcode == `OP_MEM) &&
                              (immediate[7:2] == 6'd0);
    wire mem_req_valid = running && !wait_active && !mem_active &&
                         instruction_valid && mem_encoding_valid;
    wire mem_req_ready;
    wire mem_resp_valid;
    wire [15:0] mem_resp_rdata;

    wire shared_req_valid;
    wire shared_req_ready;
    wire shared_req_write;
    wire [7:0] shared_req_addr;
    wire [15:0] shared_req_wdata;
    wire [1:0] shared_req_wstrb;
    wire shared_resp_valid;
    wire shared_resp_ready;
    wire [15:0] shared_resp_rdata;
    memory_arbiter u_mem_arb (
        .clk(clk), .rst_n(rst_n),
        .cpu_req_valid(mem_req_valid),
        .cpu_req_ready(mem_req_ready),
        .cpu_req_write(operand[3]),
        .cpu_req_addr(reg_b),
        .cpu_req_wdata({reg_a, reg_a}),
        .cpu_req_wstrb(operand[2] ? 2'b10 : 2'b01),
        .cpu_resp_valid(mem_resp_valid),
        .cpu_resp_ready(running && mem_active),
        .cpu_resp_rdata(mem_resp_rdata),
        .host_req_valid(host_req_valid),
        .host_req_ready(host_req_ready),
        .host_req_write(host_req_write),
        .host_req_addr(host_req_addr),
        .host_req_wdata(host_req_wdata),
        .host_req_wstrb(host_req_wstrb),
        .host_resp_valid(host_resp_valid),
        .host_resp_ready(host_resp_ready),
        .host_resp_rdata(host_resp_rdata),
        .mem_req_valid(shared_req_valid),
        .mem_req_ready(shared_req_ready),
        .mem_req_write(shared_req_write),
        .mem_req_addr(shared_req_addr),
        .mem_req_wdata(shared_req_wdata),
        .mem_req_wstrb(shared_req_wstrb),
        .mem_resp_valid(shared_resp_valid),
        .mem_resp_ready(shared_resp_ready),
        .mem_resp_rdata(shared_resp_rdata)
    );
    data_memory u_dmem (
        .clk(clk), .rst_n(rst_n),
        .req_valid(shared_req_valid),
        .req_ready(shared_req_ready),
        .req_write(shared_req_write),
        .req_addr(shared_req_addr),
        .req_wdata(shared_req_wdata),
        .req_wstrb(shared_req_wstrb),
        .resp_valid(shared_resp_valid),
        .resp_ready(shared_resp_ready),
        .resp_rdata(shared_resp_rdata)
    );

// Shared arithmetic unit
wire [7:0] alu_rhs;
wire [7:0] alu_result;

assign alu_rhs = (opcode == `OP_DEC)
                 ? 8'hFF : reg_b;

assign alu_result = reg_a + alu_rhs;


    // =========================================
    // CENTRALIZED REGISTER WRITEBACK SIGNALS
    // =========================================

    
    // Shared GPIO selection and control
    wire [2:0] gpio_pin;
    wire gpio_read_bit;
    wire gpio_write_en;
    wire gpio_write_bit;

    assign gpio_pin =
        ((opcode == `OP_SET) ||
         (opcode == `OP_JMP_PIN))
        ? operand[2:0] : immediate[2:0];

    assign gpio_read_bit = gpio_in[gpio_pin];

    assign gpio_write_en =
        (opcode == `OP_SET) ||
        (opcode == `OP_OUT);

    assign gpio_write_bit =
        (opcode == `OP_SET)
        ? immediate[0] : reg_a[0];

    reg       reg_write_en;

    reg [1:0] reg_write_addr;
    reg [7:0] reg_write_data;

    always @* begin

        // Default values prevent latch inference
        reg_write_en   = 1'b0;
        reg_write_addr = operand[1:0];
        reg_write_data = 8'd0;

        case (opcode)

            // MOV
            `OP_MOV: begin
                reg_write_en   = 1'b1;
                reg_write_data = immediate;
            end

            // DIR_SHIFT
            `OP_DIR: begin
                if (operand[3] && immediate[7]) begin
                    reg_write_en   = 1'b1;
                    reg_write_addr = immediate[1:0];
                    reg_write_data = reg_b >> 1;
                end
            end

            // IN and IN_SHIFT
            `OP_IN: begin
                reg_write_en = 1'b1;

                if (operand[3])
                    reg_write_data = {
                        reg_a[6:0],
                        gpio_read_bit
                    };
                else
                    reg_write_data = {
                        7'd0,
                        gpio_read_bit
                    };
            end

            // OUT_SHIFT
            `OP_OUT: begin
                if (operand[3]) begin
                    reg_write_en   = 1'b1;
                    reg_write_data = reg_a >> 1;
                end
            end

            // SHIFT
            `OP_SHIFT: begin
                reg_write_en = 1'b1;

                if (immediate[0])
                    reg_write_data = reg_a >> 1;
                else
                    reg_write_data = reg_a << 1;
            end

            // DEC and DEC_JNZ
            `OP_DEC: begin
                reg_write_en   = 1'b1;
                reg_write_data = alu_result;
            end

            // ADD
            `OP_ADD: begin
                reg_write_en   = 1'b1;
                reg_write_data = alu_result;
            end

            default: begin
                reg_write_en = 1'b0;
            end

        endcase

    end

    // Compute the address of the next instruction before the execute edge.
    // A branch can therefore request its target on that same edge.
    always @* begin
        next_pc = {1'b0, pc} + 9'd1;
        continue_instruction = 1'b1;
        case (opcode)
            `OP_JMP: next_pc = {1'b0, immediate};
            `OP_JNZ: if (reg_a != 8'd0)
                         next_pc = {1'b0, immediate};
            `OP_DEC: if (operand[3] && reg_a != 8'd1)
                         next_pc = {1'b0, immediate};
            `OP_JMP_PIN: if (gpio_read_bit)
                             next_pc = {1'b0, immediate};
            `OP_NOP, `OP_MOV, `OP_IN, `OP_SHIFT, `OP_ADD,
            `OP_SET, `OP_DIR, `OP_OUT, `OP_TIMER: begin end
            default: continue_instruction = 1'b0;
        endcase

        // While waiting on a timer or memory, ignore the held decode.
        if (wait_active || mem_active) begin
            next_pc = {1'b0, pc} + 9'd1;
            continue_instruction = 1'b1;
        end
    end

    wire next_in_range = next_pc < program_words;
    wire start_fetch = !running && start && !prog_we &&
                       (program_words != 9'd0);
    wire next_fetch = running && next_in_range &&
                      (wait_active ? timer_done :
                       mem_active ? mem_resp_valid :
                       (instruction_valid && continue_instruction));

    assign fetch_req = rst_n && (start_fetch || next_fetch);
    assign fetch_addr = start_fetch ? 8'd0 : next_pc[7:0];

    instruction_memory u_imem (
        .clk(clk), .rst_n(rst_n),
        .wr_req(write_req), .wr_addr(prog_addr), .wr_data(prog_data),
        .rd_req(fetch_req), .rd_addr(fetch_addr),
        .rd_data(instruction), .rd_valid(instruction_valid)
    );

    // =========================================
    // PROGRAM MEMORY LOADING
    // =========================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            program_words <= 9'd0;
        else if (write_req) begin
            if (prog_addr == 8'd0)
                program_words <= 9'd1;
            else if (write_addr_ext == program_words)
                program_words <= program_words + 9'd1;
        end
    end

    // =========================================
    // EXECUTION ENGINE
    // =========================================

    integer i;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            pc               <= 8'd0;
            running          <= 1'b0;
            done             <= 1'b0;
            gpio_out         <= 8'd0;
            gpio_dir         <= 8'd0;
            timer_start      <= 1'b0;
            timer_load_value <= 16'd0;
            wait_active      <= 1'b0;
            mem_active       <= 1'b0;
            mem_pending_write <= 1'b0;
            mem_pending_high <= 1'b0;
            mem_pending_reg  <= 2'd0;

            for (i = 0; i < 4; i = i + 1)
                regs[i] <= 8'd0;

        end else begin

            done        <= 1'b0;
            timer_start <= 1'b0;

            // IDLE: prime SRAM on the same edge that accepts START.
            if (!running) begin
                if (start && !prog_we) begin
                    pc          <= 8'd0;
                    running     <= (program_words != 9'd0);
                    done        <= (program_words == 9'd0);
                    wait_active <= 1'b0;
                end
            end else begin
                if (wait_active) begin
                    // Fetch the following instruction when the timer completes.
                    if (timer_done) begin
                        wait_active <= 1'b0;
                        if (next_in_range)
                            pc <= next_pc[7:0];
                        else begin
                            running <= 1'b0;
                            done    <= 1'b1;
                        end
                    end
                end else if (mem_active) begin
                    // Retire exactly once, when the data controller responds.
                    if (mem_resp_valid) begin
                        mem_active <= 1'b0;

                        if (!mem_pending_write)
                            regs[mem_pending_reg] <= mem_pending_high ?
                                mem_resp_rdata[15:8] : mem_resp_rdata[7:0];

                        if (next_in_range)
                            pc <= next_pc[7:0];
                        else begin
                            running <= 1'b0;
                            done <= 1'b1;
                        end
                    end
                end else if (!instruction_valid) begin
                    // Never execute an invalid SRAM response.
                    running <= 1'b0;
                    done    <= 1'b1;
                end else begin
                    // Keep PC and SRAM response aligned.
                    if (continue_instruction) begin
                        if (next_in_range)
                            pc <= next_pc[7:0];
                        else begin
                            running <= 1'b0;
                            done    <= 1'b1;
                        end
                    end

                    // CENTRALIZED REGISTER WRITEBACK
                    if (reg_write_en)
                        regs[reg_write_addr]
                            <= reg_write_data;


                    if (gpio_write_en)
                        gpio_out[gpio_pin] <= gpio_write_bit;

                    case (opcode)

                        `OP_NOP,
                        `OP_MOV,
                        `OP_IN,
                        `OP_SHIFT,
                        `OP_ADD: begin
                            // Register operations handled
                            // by centralized writeback
                        end

                        // SET
                        `OP_SET: begin
                            // Handled by shared GPIO writeback
                        end

                        // DIR / DIR_REG / DIR_SHIFT
                        `OP_DIR: begin

                            if (operand[3])
                                gpio_dir[operand[2:0]]
                                    <= reg_b[0];
                            else
                                gpio_dir[operand[2:0]]
                                    <= immediate[0];

                        end

                        // OUT / OUT_SHIFT
                        `OP_OUT: begin

                            // Handled by shared GPIO writeback

                        end

                        // DEC / DEC_JNZ: writeback and next_pc handle both.
                        `OP_DEC: begin end

                        // TIMER / TIMER_LO / TIMER_HI
                        `OP_TIMER: begin

                            case (operand)

                                4'h0:
                                    timer_load_value
                                        <= {8'd0, immediate};

                                4'h1:
                                    timer_load_value[7:0]
                                        <= immediate;

                                4'h2:
                                    timer_load_value[15:8]
                                        <= immediate;

                                default:
                                    timer_load_value
                                        <= {8'd0, immediate};

                            endcase

                        end

                        // WAIT
                        `OP_WAIT: begin
                            timer_start <= 1'b1;
                            wait_active <= 1'b1;
                        end

                        // Branches are handled by the shared next_pc logic.
                        `OP_JMP, `OP_JNZ, `OP_JMP_PIN: begin end

                        // Data SRAM access. Start only on a valid encoding
                        // and an accepted request. The PC stays here while
                        // waiting, and the following fetch occurs on response.
                        `OP_MEM: begin
                            if (mem_req_valid && mem_req_ready) begin
                                mem_active <= 1'b1;
                                mem_pending_write <= operand[3];
                                mem_pending_high <= operand[2];
                                mem_pending_reg <= operand[1:0];
                            end else begin
                                // Reserved encoding or unexpected busy SRAM.
                                running <= 1'b0;
                                done <= 1'b1;
                            end
                        end

                        // HALT
                        `OP_HALT: begin
                            running <= 1'b0;
                            done    <= 1'b1;
                        end

                        // INVALID OPCODE
                        default: begin
                            running <= 1'b0;
                            done    <= 1'b1;
                        end

                    endcase

                end

            end

        end

    end

endmodule

`default_nettype wire
