module delay_line #(parameter int W = 32, parameter int N = 24) (
    input  logic         clk,
    input  logic [W-1:0] d,
    output logic [W-1:0] q
);
    logic [W-1:0] sr [0:N-1];
    always_ff @(posedge clk) begin
        sr[0] <= d;
        for (int k = 1; k < N; k++) sr[k] <= sr[k-1];
    end
    assign q = sr[N-1];
endmodule