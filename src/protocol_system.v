`default_nettype none

module protocol_system (
    input wire host_cs,
    input wire host_sclk,
    input wire host_mosi,
    input wire host_readback,
    output wire host_miso,
    output wire host_ready,
    output wire host_done,
    output wire host_error,

    input wire clk,
    input wire rst_n,

    // External programming interface
    input wire serial_data,
    input wire serial_clk,
    input wire load_en,

    // Execution control
    input wire start,

    // External GPIO pad interface (dir=1 means drive output)
    input wire [7:0] gpio_in,
    output wire [7:0] gpio_dir,

    // Status signals
    output wire running,
    output wire done,
    output wire loading,
    output wire load_full,

    // GPIO output
    output wire [7:0] gpio_out
);

    // Internal connections between modules
    wire [15:0] prog_data;
    wire [7:0]  prog_addr;
    wire        prog_we;

    // Control signals
    wire engine_start;
    wire start_pulse;
    wire timer_start;
    wire [15:0] timer_load_value;
    wire timer_done;
    wire timer_busy;
    wire [7:0] engine_gpio_out;
    wire [7:0] engine_gpio_dir;
    wire [7:0] sampled_gpio_in;

    // Synchronization registers
    reg load_meta, load_sync, load_prev;
    reg start_meta, start_sync, start_prev;

    reg load_active;

    // Synchronize external control signals
    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            load_meta  <= 1'b0;
            load_sync  <= 1'b0;
            load_prev  <= 1'b0;

            start_meta <= 1'b0;
            start_sync <= 1'b0;
            start_prev <= 1'b0;

        end else begin

            load_meta <= load_en;
            load_sync <= load_meta;
            load_prev <= load_sync;

            start_meta <= start;
            start_sync <= start_meta;
            start_prev <= start_sync;

        end

    end

    // Detect rising edge of start
    assign start_pulse =
        start_sync & ~start_prev;

    // Accept loading only when engine is idle
    always @(posedge clk or negedge rst_n) begin

        if (!rst_n)
            load_active <= 1'b0;

        else if (!load_sync)
            load_active <= 1'b0;

        else if (load_sync && !load_prev)
            load_active <= !running;

    end

    // Prevent execution during programming
    assign engine_start =
        start_pulse &&
        !load_sync &&
        !load_active &&
        !loading &&
        !prog_we &&
        !running;

    // Reuse existing program loader
    program_loader u_loader (

        .clk(clk),
        .rst_n(rst_n),

        .serial_data(serial_data),
        .serial_clk(serial_clk),
        .load_en(load_active),

        .prog_data(prog_data),
        .prog_addr(prog_addr),
        .prog_we(prog_we),

        .load_full(load_full),
        .loading(loading)

    );

    // Reuse existing protocol engine
    wire host_req_valid;
    wire host_req_ready;
    wire host_req_write;
    wire [7:0] host_req_addr;
    wire [15:0] host_req_wdata;
    wire [1:0] host_req_wstrb;
    wire host_resp_valid;
    wire host_resp_ready;
    wire [15:0] host_resp_rdata;
    data_host u_host (
        .clk(clk), .rst_n(rst_n),
        .cs(host_cs), .sclk(host_sclk), .mosi(host_mosi),
        .readback(host_readback), .miso(host_miso),
        .ready(host_ready), .done(host_done), .error(host_error),
        .req_valid(host_req_valid),
        .req_ready(host_req_ready),
        .req_write(host_req_write),
        .req_addr(host_req_addr),
        .req_wdata(host_req_wdata),
        .req_wstrb(host_req_wstrb),
        .resp_valid(host_resp_valid),
        .resp_ready(host_resp_ready),
        .resp_rdata(host_resp_rdata)
    );

    protocol_engine u_engine (
        .host_req_valid(host_req_valid),
        .host_req_ready(host_req_ready),
        .host_req_write(host_req_write),
        .host_req_addr(host_req_addr),
        .host_req_wdata(host_req_wdata),
        .host_req_wstrb(host_req_wstrb),
        .host_resp_valid(host_resp_valid),
        .host_resp_ready(host_resp_ready),
        .host_resp_rdata(host_resp_rdata),

        .clk(clk),
        .rst_n(rst_n),

        .prog_data(prog_data),
        .prog_addr(prog_addr),
        .prog_we(prog_we),

        .start(engine_start),

        .timer_start(timer_start),
        .timer_load_value(timer_load_value),
        .timer_done(timer_done),

        .gpio_in(sampled_gpio_in),
        .gpio_dir(engine_gpio_dir),

        .running(running),
        .done(done),

        .gpio_out(engine_gpio_out)

    );

    timer u_timer (
        .clk(clk),
        .rst_n(rst_n),
        .start(timer_start),
        .load_value(timer_load_value),
        .busy(timer_busy),
        .done(timer_done)
    );

    gpio u_gpio (
        .pad_in(gpio_in),
        .core_out(engine_gpio_out),
        .core_dir(engine_gpio_dir),
        .sampled_in(sampled_gpio_in),
        .pad_out(gpio_out),
        .pad_oe(gpio_dir)
    );

endmodule

`default_nettype wire
