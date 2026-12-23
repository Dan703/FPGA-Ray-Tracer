module kb_keys (
    input  logic        clk, rst,
    input  logic [7:0]  code,
    input  logic        valid,
    output logic [9:0]  keys    // 0 W, 1 A, 2 S, 3 D, 4 Q, 5 E, 6 Left, 7 Right, 8 Up, 9 Down
);
    logic brk, ext;

    always_ff @(posedge clk) begin
        if (rst) begin
            keys <= '0;
            brk  <= 1'b0;
            ext  <= 1'b0;
        end else if (valid) begin
            if (code == 8'hE0)      ext <= 1'b1;
            else if (code == 8'hF0) brk <= 1'b1;
            else begin
                if (!ext) begin
                    case (code)
                        8'h1D: keys[0] <= !brk;
                        8'h1C: keys[1] <= !brk;
                        8'h1B: keys[2] <= !brk;
                        8'h23: keys[3] <= !brk;
                        8'h15: keys[4] <= !brk;
                        8'h24: keys[5] <= !brk;
                        default: ;
                    endcase
                end else begin
                    case (code)
                        8'h6B: keys[6] <= !brk;
                        8'h74: keys[7] <= !brk;
                        8'h75: keys[8] <= !brk;
                        8'h72: keys[9] <= !brk;
                        default: ;
                    endcase
                end
                brk <= 1'b0;
                ext <= 1'b0;
            end
        end
    end
endmodule