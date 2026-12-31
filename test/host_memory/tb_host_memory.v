`timescale 1ns/1ps
module tb_host_memory;
    reg clk=0, rst_n=0;
    always #10 clk=~clk;
    reg [7:0] ui=0;
    wire [7:0] uo,uio_out,uio_oe;
    tt_um_priyanshi_protocol dut(
        .clk(clk),.rst_n(rst_n),.ena(1'b1),
        .ui_in(ui),.uo_out(uo),.uio_in(8'd0),
        .uio_out(uio_out),.uio_oe(uio_oe)
    );
    task tick;
        input integer n;
        begin repeat(n) @(negedge clk); end
    endtask
    task host_cmd;
        input wr;
        input [7:0] addr;
        input [15:0] data;
        reg [24:0] bits;
        integer i;
        begin
            wait(uo[5]); tick(5);
            ui[7]=0; ui[5]=0; tick(5); ui[4]=1; tick(5);
            bits={wr,addr,data};
            for(i=24;i>=0;i=i-1) begin
                ui[6]=bits[i]; tick(5); ui[5]=1; tick(5); ui[5]=0; tick(5);
            end
            ui[4]=0; tick(5);
            wait(uo[6] && uo[5]);
            if(uo[7]) $fatal(1,"Host command failed");
        end
    endtask
    task host_read;
        input [7:0] addr;
        input [15:0] expected;
        reg [15:0] value;
        integer i;
        begin
            host_cmd(0,addr,0);
            ui[7]=1; tick(5); ui[4]=1; tick(5);
            for(i=15;i>=0;i=i-1) begin
                value[i]=uo[4]; ui[5]=1; tick(5); ui[5]=0; tick(5);
            end
            ui[4]=0; tick(5); ui[7]=0; tick(5);
            if(uo[7] || value!==expected)
                $fatal(1,"Address %h expected %h got %h",addr,expected,value);
        end
    endtask
    task prog_word;
        input [15:0] word;
        integer i;
        begin
            for(i=15;i>=0;i=i-1) begin
                ui[0]=word[i]; ui[1]=0; tick(25); ui[1]=1; tick(25);
            end
            ui[1]=0; tick(25);
        end
    endtask
    initial begin
        tick(10); rst_n=1; tick(10);
        host_cmd(1,8'd0,16'hABCD);
        host_cmd(1,8'd1,16'h0000);
        host_read(8'd0,16'hABCD);
        // WAIT gives host a window to load a disjoint packet during execution.
        ui[2]=1; tick(25);
        prog_word(16'hC120); prog_word(16'hC204); prog_word(16'h7000);
        prog_word(16'h3100); prog_word(16'h3201);
        prog_word(16'hE001); prog_word(16'hE802);
        prog_word(16'hE401); prog_word(16'hEC02);
        prog_word(16'hF000);
        ui[2]=0; tick(25); ui[3]=1; tick(15); ui[3]=0;
        if(!uo[0]) $fatal(1,"Engine didn't start");
        host_cmd(1,8'd128,16'h55AA);
        if(!uo[0]) $fatal(1,"Host command did not overlap execution");
        wait(!uo[0]); tick(10);
        host_read(8'd1,16'hABCD);
        host_read(8'd128,16'h55AA);
        $display("PASS: Host write/read, firmware copy, concurrent host command");
        $finish;
    end
    initial begin #2000000; $fatal(1,"Timeout"); end
endmodule
