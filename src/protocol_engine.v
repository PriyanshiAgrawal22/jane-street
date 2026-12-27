`default_nettype none
`include "isa.vh"

module protocol_engine (
    input  wire        clk,
    input  wire        rst_n,

    // Program loading
    input  wire        prog_we,
    input  wire [4:0]  prog_addr,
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
    reg [15:0] imem [0:31];

    // Register bank
    reg [7:0] regs [0:3];

    reg [4:0] pc;
    reg wait_active;

    // =========================================
    // INSTRUCTION FETCH AND DECODE
    // =========================================

    wire [15:0] instruction;
    wire [3:0] opcode;
    wire [3:0] operand;
    wire [7:0] immediate;

    assign instruction = imem[pc];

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

    // =========================================
    // PROGRAM MEMORY LOADING
    // =========================================

    always @(posedge clk) begin

        if (rst_n && prog_we && !running && !start)
            imem[prog_addr] <= prog_data;

    end

    // =========================================
    // EXECUTION ENGINE
    // =========================================

    integer i;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            pc               <= 5'd0;
            running          <= 1'b0;
            done             <= 1'b0;
            gpio_out         <= 8'd0;
            gpio_dir         <= 8'd0;
            timer_start      <= 1'b0;
            timer_load_value <= 16'd0;
            wait_active      <= 1'b0;

            for (i = 0; i < 4; i = i + 1)
                regs[i] <= 8'd0;

        end else begin

            done        <= 1'b0;
            timer_start <= 1'b0;

            // IDLE
            if (!running) begin

                if (start && !prog_we) begin
                    pc          <= 5'd0;
                    running     <= 1'b1;
                    wait_active <= 1'b0;
                end

            end else begin

                // WAIT STATE
                if (wait_active) begin

                    if (timer_done) begin
                        wait_active <= 1'b0;
                        pc <= pc + 5'd1;
                    end

                end else begin

                    // Default next instruction
                    pc <= pc + 5'd1;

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

                        // DEC / DEC_JNZ
                        `OP_DEC: begin

                            if (operand[3]) begin
                                if (reg_a != 8'd1)
                                    pc <= immediate[4:0];
                            end

                        end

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
                            pc          <= pc;
                        end

                        // JMP
                        `OP_JMP: begin
                            pc <= immediate[4:0];
                        end

                        // JNZ
                        `OP_JNZ: begin
                            if (reg_a != 8'd0)
                                pc <= immediate[4:0];
                        end

                        // JMP_PIN
                        `OP_JMP_PIN: begin
                            if (gpio_read_bit)
                                pc <= immediate[4:0];
                        end

                        // HALT
                        `OP_HALT: begin
                            running <= 1'b0;
                            done    <= 1'b1;
                            pc      <= pc;
                        end

                        // INVALID OPCODE
                        default: begin
                            running <= 1'b0;
                            done    <= 1'b1;
                            pc      <= pc;
                        end

                    endcase

                end

            end

        end

    end

endmodule

`default_nettype wire