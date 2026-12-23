`timescale 1ns / 1ps
module seq_divider (
    input  logic        clk,
    input  logic        rst,
    input  logic        start,
    input  logic [31:0] num,
    input  logic [31:0] den,
    output logic        busy,
    output logic        done,
    output logic [31:0] quot
);
    typedef enum logic [1:0] {IDLE, RUN, DONE} state_t;
    state_t state;

    logic [47:0] dividend;
    logic [31:0] divisor;
    logic [32:0] remainder;
    logic [47:0] quotient;
    logic [5:0]  count;
    logic        neg;

    logic [31:0] num_abs, den_abs;
    assign num_abs = num[31] ? -num : num;
    assign den_abs = den[31] ? -den : den;

    logic [32:0] r_shift;
    assign r_shift = {remainder[31:0], dividend[47]};

    assign busy = (state != IDLE);

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done  <= 1'b0;
            quot  <= '0;
        end else begin
            done <= 1'b0;

            case (state)
                IDLE: begin
                    if (start) begin
                        dividend  <= {num_abs, 16'b0};
                        divisor   <= den_abs;
                        remainder <= '0;
                        quotient  <= '0;
                        count     <= 6'd47;
                        neg       <= num[31] ^ den[31];
                        state     <= RUN;
                    end
                end

                RUN: begin
                    dividend <= dividend << 1;
                    if (r_shift >= {1'b0, divisor}) begin
                        remainder <= r_shift - {1'b0, divisor};
                        quotient  <= {quotient[46:0], 1'b1};
                    end else begin
                        remainder <= r_shift;
                        quotient  <= {quotient[46:0], 1'b0};
                    end

                    if (count == 0) state <= DONE;
                    else            count <= count - 1'b1;
                end

                DONE: begin
                    quot  <= neg ? -quotient[31:0] : quotient[31:0];
                    done  <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule