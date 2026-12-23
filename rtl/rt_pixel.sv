module rt_pixel (
    input logic clk,
    input logic pix_ce,
    input logic [9:0] drawX,
    input logic [9:0] drawY,
    input logic signed [31:0] t_floor,
    input logic is_floor,
    input logic [11:0] sky_color,
    input logic signed [31:0] v_row,
    input logic signed [31:0] v_sq,
    input logic signed [31:0] v_cy,
    input logic signed [31:0] CX, CZ, CPRIME,
    input logic signed [31:0] LX, LY, LZ, NEG_CL,
    input logic signed [31:0] COS, SIN, EX, EZ,
    input  logic                sel,                          // 0 = sphere 0, 1 = sphere 1
    input  logic signed [31:0]  CX1, CZ1, CPRIME1, NEG_CL1,   // sphere 1
    output logic [11:0] color,
    output logic                hit,                          // sphere is visible at this pixel
    output logic signed [31:0]  hit_t                         // its distance, valid when hit
);
    // sel travels with the pixel, so each stage picks the matching sphere
    logic sel_s1, sel_s2, sel_s3, sel_s78;
    logic signed [31:0] cx_m, cx_o, cz_m, cp_m, ncl_m, t_s80, t_s81;
    assign cx_m  = sel_s1  ? CX1     : CX;       // for b
    assign cx_o  = sel_s2  ? CX1     : CX;       // for the shadow offset
    assign cz_m  = sel_s2  ? CZ1     : CZ;
    assign cp_m  = sel_s3  ? CPRIME1 : CPRIME;
    assign ncl_m = sel_s78 ? NEG_CL1 : NEG_CL;
    delay_line #(.W(1), .N(78)) d_sel (.clk(clk), .d(sel), .q(sel_s78));
    localparam logic signed [31:0] INV_320 = 32'sd205;
    localparam logic signed [31:0] ONE    = 32'sh0001_0000;   // 1.0
    localparam logic signed [31:0] AMB    = 32'sd9830;    // 0.15
    localparam logic signed [31:0] K85    = 32'sd55706;   // 0.85
    localparam logic signed [31:0] NEAR_LIM = 32'sh0040_0000;  // 64.0

    // combinational
    logic signed [10:0] col_off;
    (* use_dsp = "no" *) logic signed [31:0] u;   // constant multiply, keep in LUTs
    logic signed [63:0] bb_full, ac_full, r_full, g_full;
    (* use_dsp = "no" *) logic signed [63:0] shade_full;   // constant multiply
    logic               check, shadow;

    // narrowed multiplies: one 25x18 DSP48E1 each
    logic signed [17:0] u18, v18, cos18, sin18;          // Q16.16, must stay within +/-2
    logic signed [24:0] tf_h, px_h, pz_h;                // value / 2, so range is +/-512
    logic signed [35:0] uu_n;
    logic signed [42:0] prod_n, ucx_n, ulx_n, vly_n, pxc_n, pzs_n, pxs_n, pzc_n;

    // clamp to 25 bits (+/-256) so large values don't wrap around
    function automatic logic signed [24:0] sat25(input logic signed [31:0] x);
        if (x > 32'sh00FF_FFFF)      sat25 = 25'sh0FF_FFFF;
        else if (x < -32'sh0100_0000) sat25 = 25'sh100_0000;
        else                          sat25 = x[24:0];
    endfunction

    // stage 1
    logic signed [31:0] u_s1, t_floor_s1, v_sq_s1, v_cy_s1, v_s1;
    logic               is_floor_s1;
    logic        [11:0] sky_s1;

    // stage 2
    logic signed [31:0] px_s2, pz_s2, uu_s2, ucx_s2, v_sq_s2, v_cy_s2, t_floor_s2, dl_s2;
    logic               is_floor_s2;
    logic        [11:0] sky_s2;

    // stage 3
    logic signed [31:0] a_s3, b_s3, t_floor_s3, dl_s3, ox_s3, oz_s3, wx_s3, wz_s3;
    logic        [11:0] sky_s3;
    logic               is_floor_s3, far_s4;


    // stage 4
    logic signed [31:0] a_s4, b_s4, bb_s4, ac_s4, t_floor_s4, dl_s4, h_s4, cc_s4;
    logic               bneg_s4, is_floor_s4;
    logic        [11:0] bg_s4;

    // stage 5
    logic               hit_s5, is_floor_s5;
    logic        [11:0] bg_s5;
    logic signed [31:0] a_s5, b_s5, delta_s5, t_floor_s5, dl_s5;

    // sqrt stages
    logic [47:0] sqrt_in;
    logic [23:0] sqrt_out;

    //delay stages
    logic signed [31:0] a_d, b_d, t_floor_d, dl_d, dl_d2;
    logic               hit_d, is_floor_d;
    logic        [11:0] bg_d;

    // stage 30
    logic signed [31:0] near_s30, atf_s30, a_s30, dl_s30;
    logic               hit_s30, is_floor_s30, win_d2;
    logic        [11:0] bg_s30, bg_d2; 

    // stage 31
    logic               sphere_wins_s31;
    logic        [11:0] bg_s31;
    logic signed [31:0] dl_s31;

    // stage 79
    logic signed [31:0] t_div, ndl_s79;
    logic [11:0] bg_s79;
    logic        win_s79;

    // stage 80
    logic signed [31:0] diff_s80;
    logic [11:0] bg_s80;
    logic        win_s80;

    //stage 81
    logic signed [31:0] shade_s81;
    logic [11:0] bg_s81;
    logic        win_s81;

    //dithering
    logic [3:0] bayer;
    logic [1:0] x_lo;

    logic [3:0]  fog;
    logic [11:0] bg_out;


    assign col_off  = $signed({1'b0, drawX}) - 11'sd320;
    assign u        = col_off * INV_320;
    assign u18      = u_s1[17:0];
    assign v18      = v_s1[17:0];
    assign cos18    = COS[17:0];
    assign sin18    = SIN[17:0];
    assign tf_h     = t_floor_s1[25:1];
    assign px_h     = px_s2[25:1];
    assign pz_h     = pz_s2[25:1];
    assign prod_n   = tf_h * u18;
    assign uu_n     = u18 * u18;
    assign ucx_n    = sat25(cx_m) * u18;
    assign check = wx_s3[16] ^ wz_s3[16];    
    assign sqrt_in = delta_s5[31] ? 48'd0 : {delta_s5, 16'b0};
    assign ulx_n    = sat25(LX) * u18;
    assign vly_n    = sat25(LY) * v18;
    assign shade_full = diff_s80 * K85;
    assign r_full = shade_s81 * 15 + (bayer << 12);
    assign g_full = shade_s81 * 3  + (bayer << 12);
    assign pxc_n = px_h * cos18;
    assign pzs_n = pz_h * sin18;
    assign pxs_n = px_h * sin18;
    assign pzc_n = pz_h * cos18;

    // b*b and a*CPRIME: full precision, two DSPs each
    logic signed [24:0] b25, a25;
    logic signed [7:0]  b_hi;
    logic signed [14:0] cp_hi;
    logic signed [17:0] b_lo, cp_lo;
    logic signed [42:0] bb_h, bb_l, ac_h, ac_l;
    assign b25     = sat25(b_s3);                        // |b| < 256
    assign b_hi    = b25[24:17];
    assign b_lo    = {1'b0, b25[16:0]};
    assign bb_h    = b25 * b_hi;
    assign bb_l    = b25 * b_lo;
    assign bb_full = (64'(bb_h) <<< 17) + 64'(bb_l);
    assign a25     = a_s3[24:0];
    assign cp_hi   = cp_m[31:17];
    assign cp_lo   = {1'b0, cp_m[16:0]};
    assign ac_h    = a25 * cp_hi;
    assign ac_l    = a25 * cp_lo;
    assign ac_full = (64'(ac_h) <<< 17) + 64'(ac_l);

    // floor vs sphere depth (a < 4) and diffuse term (|d.L| < 8)
    logic signed [17:0] a_h, dl_h;
    logic signed [24:0] tfd_h, t25;
    logic signed [42:0] atf_n, ndl_n;
    assign a_h   = a_d[18:1];
    assign tfd_h = t_floor_d[25:1];
    assign atf_n = tfd_h * a_h;
    assign t25   = sat25(t_div);
    assign dl_h  = (dl_d2 >  32'sh0007_FFFF) ? 18'sh1FFFF :
                   (dl_d2 < -32'sh0008_0000) ? 18'sh20000 : dl_d2[19:2];
    assign ndl_n = t25 * dl_h;

    // shadow test: only used when far_s4 is low (|ox|, |oz| <= 64)
    logic signed [17:0] ox_h, oz_h, h_h;
    logic signed [24:0] h25;
    logic signed [42:0] hx_n, hz_n, oxx_n, ozz_n, hh_n;
    assign ox_h   = ox_s3[23:6];
    assign oz_h   = oz_s3[23:6];
    assign hx_n   = sat25(LX) * ox_h;
    assign hz_n   = sat25(LZ) * oz_h;
    assign oxx_n  = $signed(ox_s3[24:0]) * ox_h;
    assign ozz_n  = $signed(oz_s3[24:0]) * oz_h;
    assign h25    = sat25(h_s4);
    assign h_h    = h25[24:7];
    assign hh_n   = h25 * h_h;
    assign shadow = is_floor_s4 && !far_s4 && h_s4[31] && ($unsigned(32'(hh_n >>> 9)) >= cc_s4);

    assign fog = (drawY > 10'd240 && drawY < 10'd256) ? 4'(10'd256 - drawY) : 4'd0;
    assign bg_out = (bayer < fog) ? 12'hADF : bg_s81;

    always_comb begin
        case ({drawY[1:0], x_lo})
            4'h0: bayer = 0;   4'h1: bayer = 8;   4'h2: bayer = 2;   4'h3: bayer = 10;
            4'h4: bayer = 12;  4'h5: bayer = 4;   4'h6: bayer = 14;  4'h7: bayer = 6;
            4'h8: bayer = 3;   4'h9: bayer = 11;  4'hA: bayer = 1;   4'hB: bayer = 9;
            4'hC: bayer = 15;  4'hD: bayer = 7;   4'hE: bayer = 13;  4'hF: bayer = 5;
        endcase
    end



    isqrt_pipe u_sqrt (.clk(clk), .x(sqrt_in), .root_out(sqrt_out));
    div_pipe u_div (.clk(clk), .num(near_s30), .den(a_s30), .quot(t_div));

    //sqrt pipe delay
    delay_line #(.W(1))  d_hit   (.clk(clk), .d(hit_s5),      .q(hit_d));
    delay_line #(.W(32)) d_a     (.clk(clk), .d(a_s5),        .q(a_d));
    delay_line #(.W(32)) d_b     (.clk(clk), .d(b_s5),        .q(b_d));
    delay_line #(.W(32)) d_tf    (.clk(clk), .d(t_floor_s5),  .q(t_floor_d));
    delay_line #(.W(1))  d_floor (.clk(clk), .d(is_floor_s5), .q(is_floor_d));
    delay_line #(.W(12)) d_bg    (.clk(clk), .d(bg_s5),       .q(bg_d));
    delay_line #(.W(32)) d_dl    (.clk(clk), .d(dl_s5),       .q(dl_d));

    //div pipe delay
    delay_line #(.W(1),  .N(47)) d_win  (.clk(clk), .d(sphere_wins_s31), .q(win_d2));
    delay_line #(.W(12), .N(47)) d_bg2  (.clk(clk), .d(bg_s31),          .q(bg_d2));
    delay_line #(.W(32), .N(47)) d_dl2  (.clk(clk), .d(dl_s31),          .q(dl_d2));
    delay_line #(.W(2), .N(81)) d_x (.clk(clk), .d(drawX[1:0]), .q(x_lo));


    always_ff @(posedge clk) begin
        if (pix_ce) begin
            sel_s1 <= sel;
            sel_s2 <= sel_s1;
            sel_s3 <= sel_s2;
            t_s80 <= t_div;
            t_s81 <= t_s80;
            hit_t <= t_s81;
            hit   <= win_s81;

            // stage 1
            u_s1 <= u;
            t_floor_s1 <= t_floor;
            is_floor_s1 <= is_floor;
            sky_s1 <= sky_color;
            v_sq_s1 <= v_sq;
            v_cy_s1 <= v_cy;
            v_s1 <= v_row;

            // stage 2
            px_s2 <= 32'(prod_n >>> 15);
            pz_s2 <= -t_floor_s1;
            uu_s2 <= 32'(uu_n >>> 16);
            ucx_s2 <= 32'(ucx_n >>> 16);
            v_sq_s2 <= v_sq_s1;
            v_cy_s2 <= v_cy_s1;
            is_floor_s2 <= is_floor_s1;
            t_floor_s2 <= t_floor_s1;
            sky_s2 <= sky_s1;
            dl_s2 <= 32'(ulx_n >>> 16) + 32'(vly_n >>> 16) - LZ;

            // stage 3
            a_s3 <= uu_s2 + v_sq_s2 + ONE;
            b_s3 <= -(ucx_s2 + v_cy_s2 - cz_m);
            t_floor_s3 <= t_floor_s2;
            is_floor_s3 <= is_floor_s2;
            dl_s3 <= dl_s2;
            ox_s3 <= px_s2 - cx_o;           
            oz_s3 <= pz_s2 - cz_m;     
            wx_s3 <= 32'(pxc_n >>> 15) + 32'(pzs_n >>> 15) + EX;
            wz_s3 <= 32'(pzc_n >>> 15) - 32'(pxs_n >>> 15) + EZ;
            sky_s3 <= sky_s2;  


            //stage 4
            bb_s4 <= bb_full[47:16];
            ac_s4 <= ac_full[47:16];
            bneg_s4 <= b_s3[31];
            b_s4 <= b_s3;
            bg_s4 <= is_floor_s3 ? (check ? 12'h333 : 12'hDDD) : sky_s3;
            t_floor_s4 <= t_floor_s3;
            is_floor_s4 <= is_floor_s3;
            a_s4 <= a_s3;
            dl_s4 <= dl_s3;
            h_s4 <= 32'(hx_n >>> 10) + 32'(hz_n >>> 10) - LY;            
            cc_s4 <= 32'(oxx_n >>> 10) + 32'(ozz_n >>> 10);
            far_s4 <= (ox_s3 > NEAR_LIM) || (ox_s3 < -NEAR_LIM) || (oz_s3 > NEAR_LIM) || (oz_s3 < -NEAR_LIM);


            // stage 5
            hit_s5 <= ((bb_s4 - ac_s4) >= 0) && bneg_s4;
            delta_s5 <= (bb_s4 - ac_s4);
            t_floor_s5 <= t_floor_s4;
            is_floor_s5 <= is_floor_s4;
            a_s5 <= a_s4;
            b_s5 <= b_s4;
            dl_s5 <= dl_s4;
            bg_s5 <= shadow ? {1'b0, bg_s4[11:9], 1'b0, bg_s4[7:5], 1'b0, bg_s4[3:1]} : bg_s4;

            
            //stage 30
            near_s30 <= -b_d - $signed({8'b0, sqrt_out});
            atf_s30 <= 32'(atf_n >>> 14);
            hit_s30 <= hit_d;
            is_floor_s30 <= is_floor_d;
            bg_s30 <= bg_d;
            a_s30  <= a_d;
            dl_s30 <= dl_d;

            //stage 31
            sphere_wins_s31 <= hit_s30 && (!is_floor_s30 || near_s30 < atf_s30);
            bg_s31  <= bg_s30;
            dl_s31 <= dl_s30;

            //stage 79
            ndl_s79 <= 32'(ndl_n >>> 14) + ncl_m;        // t(d·L) − c·L
            win_s79 <= win_d2;
            bg_s79 <= bg_d2;

            //stage 80
            diff_s80 <= (ndl_s79 < 0) ? 32'sd0 : (ndl_s79 > ONE) ? ONE : ndl_s79;
            win_s80 <= win_s79;
            bg_s80 <= bg_s79;

            //stage 81
            shade_s81 <= AMB + shade_full[47:16];   //0.15 + 0.85*diffuse
            win_s81 <= win_s80;
            bg_s81 <= bg_s80;

            //stage 82
            color <= win_s81 ? {r_full[19:16], 2'b00, g_full[17:16], 2'b00, g_full[17:16]} : bg_out;
        end
    end 
endmodule