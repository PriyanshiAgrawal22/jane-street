`default_nettype none
module data_host (
    input wire clk, rst_n,
    input wire cs, sclk, mosi, readback,
    output wire miso, ready,
    output reg done, error,
    output wire req_valid,
    input wire req_ready,
    output wire req_write,
    output wire [7:0] req_addr,
    output wire [15:0] req_wdata,
    output wire [1:0] req_wstrb,
    input wire resp_valid,
    output wire resp_ready,
    input wire [15:0] resp_rdata
);
    reg cs_m, cs_s, cs_prev, sk_m, sk_s, sk_prev;
    reg di_m, di_s, rb_m, rb_s;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cs_m<=0; cs_s<=0; cs_prev<=0;
            sk_m<=0; sk_s<=0; sk_prev<=0;
            di_m<=0; di_s<=0; rb_m<=0; rb_s<=0;
        end else begin
            cs_m<=cs; cs_s<=cs_m; cs_prev<=cs_s;
            sk_m<=sclk; sk_s<=sk_m; sk_prev<=sk_s;
            di_m<=mosi; di_s<=di_m; rb_m<=readback; rb_s<=rb_m;
        end
    end

    localparam IDLE=2'd0, REQUEST=2'd1, RESPONSE=2'd2;
    reg [1:0] state;
    reg frame_active, frame_read, overflow;
    reg [4:0] count;
    reg [24:0] command;
    reg [15:0] result, tx_shift;
    wire cs_rise=cs_s && !cs_prev;
    wire cs_fall=!cs_s && cs_prev;
    wire sk_rise=sk_s && !sk_prev;

    assign ready=rst_n && state==IDLE && !cs_s && !frame_active;
    assign miso=frame_active && frame_read && tx_shift[15];
    assign req_valid=rst_n && state==REQUEST;
    assign req_write=command[24];
    assign req_addr=command[23:16];
    assign req_wdata=command[15:0];
    assign req_wstrb=2'b11;
    assign resp_ready=rst_n && state==RESPONSE;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state<=IDLE; frame_active<=0; frame_read<=0;
            overflow<=0; count<=0; command<=0;
            result<=0; tx_shift<=0; done<=0; error<=0;
        end else begin
            if (req_valid && req_ready)
                state<=RESPONSE;
            if (resp_valid && resp_ready) begin
                result<=resp_rdata;
                done<=1;
                state<=IDLE;
            end
            if (cs_rise) begin
                if (state==IDLE && (!rb_s || done)) begin
                    frame_active<=1;
                    frame_read<=rb_s;
                    count<=0;
                    overflow<=0;
                    error<=0;
                    if (rb_s) tx_shift<=result;
                    else begin command<=0; done<=0; end
                end else begin
                    frame_active<=0;
                    error<=1;
                end
            end else if (cs_s && sk_rise && frame_active) begin
                if ((!frame_read && count<25) ||
                    (frame_read && count<16)) begin
                    count<=count+1'b1;
                    if (frame_read) tx_shift<={tx_shift[14:0],1'b0};
                    else command<={command[23:0],di_s};
                end else overflow<=1;
            end
            if (cs_fall && frame_active) begin
                frame_active<=0;
                if (overflow || (!frame_read && count!=25) ||
                    (frame_read && count!=16)) error<=1;
                else if (!frame_read) state<=REQUEST;
            end
        end
    end
endmodule
`default_nettype wire
