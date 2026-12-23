module div_pipe (
    input  logic        clk,
    input  logic [31:0] num,    
    input  logic [31:0] den,    
    output logic [31:0] quot   
);

logic [47:0] dvd  [0:48];   
logic [32:0] rem  [0:48];  
logic [31:0] dv   [0:48];   
logic [47:0] q    [0:48];   


assign dvd[0] = {num, 16'b0};
assign rem[0] = '0;
assign dv[0]  = den;
assign q[0]   = '0;

genvar i;
generate
    for(i = 0; i < 48; i++) begin : stage
        logic [32:0] r_shift, d_ext;
        assign r_shift = {rem[i][31:0], dvd[i][47]};
        assign d_ext   = {1'b0, dv[i]};

        always_ff @(posedge clk) begin
            dvd[i+1] <= dvd[i] << 1;
            dv[i+1] <= dv[i];
            if (r_shift >= d_ext) begin
                rem[i+1] <= r_shift - d_ext;
                q[i+1]  <= {q[i][46:0], 1'b1};
            end else begin
                rem[i+1] <= r_shift;
                q[i+1] <= {q[i][46:0], 1'b0};
            end
        end


    end

endgenerate

assign quot = q[48][31:0];

endmodule