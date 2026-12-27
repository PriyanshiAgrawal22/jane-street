`default_nettype none

module timer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [15:0] load_value,

    output reg         busy,
    output reg         done
);

    // 16-bit countdown register
    reg [15:0] count;

    // Shared zero and terminal detection
    wire load_zero;
    wire terminal_count;

    assign load_zero      = (load_value == 16'd0);
    assign terminal_count = (count <= 16'd1);

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            count <= 16'd0;
            busy  <= 1'b0;
            done  <= 1'b0;

        end else begin

            // Done remains a one-clock pulse
            done <= 1'b0;

            // Accept a new timer request only when idle
            if (start && !busy) begin

                count <= load_value;

                busy <= !load_zero;
                done <= load_zero;

            end else if (busy) begin

                // Common countdown operation
                count <= count - 16'd1;

                // Detect timer completion
                if (terminal_count) begin

                    busy <= 1'b0;
                    done <= 1'b1;

                end

            end

        end

    end

endmodule

`default_nettype wire