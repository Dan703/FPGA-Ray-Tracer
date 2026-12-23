module ps2_rx (
    input  logic       clk, rst,
    input  logic       ps2_clk, ps2_data,
    output logic [7:0] code,
    output logic       valid
);
    logic [1:0]  clk_sync, dat_sync;
    logic [7:0]  clk_hist;
    logic        clk_f, clk_f_prev;
    logic        fall;
    logic [10:0] frame;
    logic [3:0]  count;
    logic [14:0] timeout;

    assign fall = clk_f_prev && !clk_f;

    always_ff @(posedge clk) begin
        if (rst) begin
            clk_sync   <= 2'b11;
            dat_sync   <= 2'b11;
            clk_hist   <= 8'hFF;
            clk_f      <= 1'b1;
            clk_f_prev <= 1'b1;
            frame      <= '0;
            count      <= '0;
            timeout    <= '0;
            code       <= '0;
            valid      <= 1'b0;
        end else begin
            valid <= 1'b0;

            clk_sync <= {clk_sync[0], ps2_clk};
            dat_sync <= {dat_sync[0], ps2_data};

            clk_hist <= {clk_hist[6:0], clk_sync[1]};
            if (clk_hist == 8'hFF)      clk_f <= 1'b1;
            else if (clk_hist == 8'h00) clk_f <= 1'b0;
            clk_f_prev <= clk_f;

            if (fall) begin
                timeout <= '0;
                frame   <= {dat_sync[1], frame[10:1]};
                if (count == 4'd10) begin
                    count <= '0;
                    if (frame[1] == 1'b0 && dat_sync[1] == 1'b1) begin
                        code  <= frame[9:2];
                        valid <= 1'b1;
                    end
                end else begin
                    count <= count + 4'd1;
                end
            end else if (timeout == 15'd25000) begin
                count   <= '0;
                timeout <= '0;
            end else begin
                timeout <= timeout + 15'd1;
            end
        end
    end
endmodule