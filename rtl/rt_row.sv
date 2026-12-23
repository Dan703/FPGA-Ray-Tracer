module rt_row (
    input logic clk,
    input logic rst,
    input logic pix_ce,
    input logic [9:0] drawX,
    input logic [9:0] drawY,
    output logic signed [31:0] t_floor,
    output logic is_floor,
    output logic [11:0] sky_color,
    output logic signed [31:0] v_row,    
    output logic signed [31:0] v_sq,    
    output logic signed [31:0] v_cy      
);
localparam logic signed [31:0] INV_320 = 32'sd205;
localparam logic signed [31:0] CY = 32'sd0; 

logic [9:0]         next_row;
logic signed [10:0] row_off;
(* use_dsp = "no" *) logic signed [31:0] v_next;   // constant multiply
logic signed [31:0] next_t_floor;  
logic               next_is_floor;
logic [11:0]        next_sky;     
logic               div_start;
logic               div_done;
logic signed [31:0] div_quot;
logic signed [31:0] sky_v;
logic        [3:0]  sky_k;

logic signed [63:0] v_cy_full;
logic signed [35:0] v_sq_n;                          // 18x18, one DSP
logic signed [31:0] next_v, next_v_sq, next_v_cy;

seq_divider div (
    .clk(clk), .rst(rst), .start(div_start),
    .num(-32'sh0001_0000), .den(v_next),
    .busy(), .done(div_done), .quot(div_quot)
);

assign next_row = (drawY == 10'd524) ? 10'd0 : drawY + 10'd1;
assign row_off  = 11'sd240 - $signed({1'b0, next_row});
assign v_next   = row_off * INV_320;
assign v_sq_n = $signed(v_next[17:0]) * $signed(v_next[17:0]);
assign v_cy_full = v_next * CY;
assign sky_v = v_next + $signed({19'd0, next_row[0], next_row[1], 11'd0});  // row dither
assign sky_k = 4'(sky_v >>> 13);

always_ff @(posedge clk) begin
    if (rst) begin
        is_floor <= 0;
        t_floor <= 0;
        sky_color <= 0;
        div_start <= 0;
        v_row <= 0;
        v_sq  <= 0;
        v_cy  <= 0;
    end else begin
        div_start <= 0;
        if (pix_ce && drawX == 10'd639) begin
            next_v <= v_next;
            next_v_sq <= 32'(v_sq_n >>> 16);
            next_v_cy <= v_cy_full[47:16];
            if (v_next < 0) begin
                next_is_floor <= 1;
                div_start <= 1;
            end else begin
                next_is_floor <= 0;
                next_sky <= {4'd10 - sky_k, 4'd13 - sky_k, 4'hF};
            end   
        end 
        if (div_done) begin
            next_t_floor <= div_quot;
        end 
        if (pix_ce && drawX == 799) begin
            v_row <= next_v;
            v_sq <= next_v_sq;
            v_cy <= next_v_cy;
            t_floor <= next_t_floor;
            is_floor <= next_is_floor;
            sky_color <= next_sky;
        end
    end
end

endmodule