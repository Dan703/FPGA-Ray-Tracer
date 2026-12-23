module isqrt_pipe (
    input  logic        clk,
    input  logic [47:0] x,      
    output logic [23:0] root_out 
);

    logic [47:0] xs   [0:24];   
    logic [25:0] rem  [0:24];  
    logic [23:0] root [0:24];  

    assign xs[0]   = x;
    assign rem[0]  = '0;
    assign root[0] = '0;

    genvar i;
    generate
        for (i = 0; i < 24; i++) begin : stage
            logic [25:0] r_shift, trial;
            assign r_shift = {rem[i][23:0], xs[i][47:46]};
            assign trial   = {root[i], 2'b01};

            always_ff @(posedge clk) begin
                xs[i+1] <= xs[i] << 2;
                if (r_shift >= trial) begin
                    rem[i+1] <= r_shift - trial;
                    root[i+1]  <= {root[i][22:0], 1'b1};
                end else begin
                    rem[i+1] <= r_shift;
                    root[i+1] <= {root[i][22:0], 1'b0};
                end
            end

        end
    endgenerate

    assign root_out = root[24];

endmodule