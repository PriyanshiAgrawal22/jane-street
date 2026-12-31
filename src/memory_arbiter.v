`default_nettype none
module memory_arbiter (
    input wire clk, rst_n,
    input wire cpu_req_valid,
    output wire cpu_req_ready,
    input wire cpu_req_write,
    input wire [7:0] cpu_req_addr,
    input wire [15:0] cpu_req_wdata,
    input wire [1:0] cpu_req_wstrb,
    output wire cpu_resp_valid,
    input wire cpu_resp_ready,
    output wire [15:0] cpu_resp_rdata,
    input wire host_req_valid,
    output wire host_req_ready,
    input wire host_req_write,
    input wire [7:0] host_req_addr,
    input wire [15:0] host_req_wdata,
    input wire [1:0] host_req_wstrb,
    output wire host_resp_valid,
    input wire host_resp_ready,
    output wire [15:0] host_resp_rdata,
    output wire mem_req_valid,
    input wire mem_req_ready,
    output wire mem_req_write,
    output wire [7:0] mem_req_addr,
    output wire [15:0] mem_req_wdata,
    output wire [1:0] mem_req_wstrb,
    input wire mem_resp_valid,
    output wire mem_resp_ready,
    input wire [15:0] mem_resp_rdata
);
    reg owner_host;
    wire select_host = host_req_valid && (!cpu_req_valid || !owner_host);
    assign mem_req_valid = rst_n && (cpu_req_valid || host_req_valid);
    assign cpu_req_ready = rst_n && mem_req_ready && !select_host;
    assign host_req_ready = rst_n && mem_req_ready && select_host;
    assign mem_req_write = select_host ? host_req_write : cpu_req_write;
    assign mem_req_addr = select_host ? host_req_addr : cpu_req_addr;
    assign mem_req_wdata = select_host ? host_req_wdata : cpu_req_wdata;
    assign mem_req_wstrb = select_host ? host_req_wstrb : cpu_req_wstrb;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) owner_host <= 1'b1;
        else if (mem_req_valid && mem_req_ready) owner_host <= select_host;
    assign cpu_resp_valid = rst_n && mem_resp_valid && !owner_host;
    assign host_resp_valid = rst_n && mem_resp_valid && owner_host;
    assign cpu_resp_rdata = mem_resp_rdata;
    assign host_resp_rdata = mem_resp_rdata;
    assign mem_resp_ready = owner_host ? host_resp_ready : cpu_resp_ready;
endmodule
`default_nettype wire
