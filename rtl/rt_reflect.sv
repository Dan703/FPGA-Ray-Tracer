module rt_reflect (
    input  logic               clk,
    input  logic signed [31:0] t,        // hit_t from the blue sphere
    input  logic signed [17:0] u, v,     // same pixel as t
    input  logic signed [31:0] CX, CZ,   // pass in CX1, CZ1
    input  logic signed [31:0] COS, SIN, EX, EZ,
    input  logic signed [31:0] CX0, CZ0,
    input  logic signed [31:0] LX, LY, LZ,
    input  logic        [1:0]  x_lo, y_lo,   // same pixel as u, v
    input  logic        [4:0]  ball_r, ball_g, ball_b,
    output logic signed [31:0] nx, ny, nz,
    output logic [11:0] color
);

    // stage 1
    logic signed [42:0] px, py;
    logic signed [31:0] a, a_d;  
    logic signed [35:0] uu, vv;
    logic signed [17:0] u_s1, v_s1;

    //stage 2
    logic signed [42:0] unx, vny;
    logic signed [31:0] dn, nx_s2, ny_s2, nz_s2;
    logic signed [17:0] u_s2, v_s2;

    //stage3
    logic signed [31:0] rx, ry, rz, ny_s3, nx_s3, nz_s3;
    logic signed [42:0] dnnx, dnny, dnnz;
    

    //stage 4 (div)
    logic signed [42:0] rox, roy, roz, oox, ooy, ooz, b_sq, a_c;
    logic signed [31:0] ox, oy, oz, rx_s4, ry_s4, rz_s4;
    logic signed [31:0] b, c, bb, ac, b_s6;
    logic               red_hit, red_w;
    logic signed [31:0] num, den;
    logic        [31:0] s;
    logic               sky, sky_d, sky_q, sky_w;
    logic signed [31:0] nx_d, nz_d, rx_d, rz_d;

    //stage 5
    logic signed [42:0] srx, srz;
    logic signed [31:0] qx, qz;

    //stage 6
    logic signed [42:0] xcos, xsin, zcos, zsin;
    logic signed [31:0] wx, wz, sx, sz;

    //stage 7
    logic signed [42:0] hx, hz, sxx, szz;
    logic signed [31:0] h, cc, wx_r, wz_r;
    logic               too_far, too_far_r, sky_r;

    // output
    logic signed [42:0] hh;
    logic               shadow, tile_dark;

    //reflection lighting
    logic signed [31:0] disc, b_d, rl, ol, rl_d, ol_d, s_num, s_red, ndl, diff, shade;
    logic        [23:0] root;
    logic        [7:0]  a_idx;
    logic        [11:0] red_col, red_col_d;
    logic signed [17:0] inv_a;
    logic        [17:0] inv_rom [0:255];
    logic signed [42:0] rlx, rly, rlz, olx, oly, olz;   // terms of rl and ol
    logic signed [42:0] s_inv, s_rl;                    // s_num*inv_a, s_red*rl_d
    (* use_dsp = "no" *) logic signed [42:0] shade_full;  // diff * constant

    //dithering
    logic [1:0] x_q, y_q;
    logic [3:0] bayer;
    (* use_dsp = "no" *) logic signed [31:0] r_sum, g_sum;

    //glint
    logic signed [17:0] ry_d;
    logic        [3:0]  bayer_d, k_m;
    logic signed [31:0] sky_y, sky_sum;
    logic        [11:0] sky_col;
    logic signed [42:0] rl_sq;
    logic               glint, glint_w;

    //metal ball shadows
    logic signed [31:0] bx_r, bz_r, m_r, cc_b;
    logic signed [42:0] bxx, bzz, mm;
    logic               far_b, shadow_b;

    //background fade
    logic [4:0] fog_m, fog_md;

    //different colors
    logic [7:0] p_r, p_g, p_b;

    // assigns (mults)
    assign px = ($signed(t[24:0])) * u;
    assign py = ($signed(t[24:0])) * v;
    assign unx = u_s1 * ($signed(nx[24:0]));
    assign vny = v_s1 * ($signed(ny[24:0]));
    assign dnnx = 2 * ($signed(dn[24:0]) * $signed(nx_s2[17:0]));
    assign dnny = 2 * ($signed(dn[24:0]) * $signed(ny_s2[17:0]));
    assign dnnz = 2 * ($signed(dn[24:0]) * $signed(nz_s2[17:0]));
    assign num = 32'sh0001_0000 + ny_s3;
    assign den = -ry;
    assign sky = ry > -32'sd1024;
    assign srx = $signed(s[24:0]) * $signed(rx_d[17:0]);;
    assign srz = $signed(s[24:0]) * $signed(rz_d[17:0]);
    assign xcos = $signed(qx[24:0]) * $signed(COS[17:0]);
    assign xsin = $signed(qx[24:0]) * $signed(SIN[17:0]);
    assign zcos = $signed(qz[24:0]) * $signed(COS[17:0]);
    assign zsin = $signed(qz[24:0]) * $signed(SIN[17:0]);
    assign tile_dark =  wx_r[16] ^ wz_r[16];

    // mults for object reflections
    assign uu = u * u;
    assign vv = v * v;
    assign rox = $signed(ox[24:0]) * $signed(rx_s4[17:0]);
    assign roy = $signed(oy[24:0]) * $signed(ry_s4[17:0]);
    assign roz = $signed(oz[24:0]) * $signed(rz_s4[17:0]);
    assign oox = $signed(ox[24:0]) * $signed(ox[19:2]);
    assign ooy = $signed(oy[24:0]) * $signed(oy[19:2]);
    assign ooz = $signed(oz[24:0]) * $signed(oz[19:2]);;
    assign b_sq = $signed(b[24:0]) * $signed(b[19:2]);
    assign a_c  = $signed(c[24:0]) * $signed(a_d[19:2]);
    assign red_hit = (b_s6 < 0) && (bb >= ac);
    assign hx = $signed(sx[24:0]) * $signed(LX[23:6]);
    assign hz = $signed(sz[24:0]) * $signed(LZ[23:6]);
    assign sxx = $signed(sx[24:0]) * $signed(sx[23:6]);
    assign szz = $signed(sz[24:0]) * $signed(sz[23:6]);
    assign hh = $signed(h[24:0]) * $signed(h[24:7]);
    assign too_far = (sx > 32'sh0040_0000) || (sx < -32'sh0040_0000) ||
                     (sz > 32'sh0040_0000) || (sz < -32'sh0040_0000);
    assign shadow  = !too_far_r && h[31] && ($unsigned(32'(hh >>> 9)) >= cc);
    assign disc = bb - ac;

    assign shade_full = diff * 32'sd55706;
    assign s_rl = $signed(s_red[24:0]) * $signed(rl_d[17:0]);
    assign s_inv = $signed(s_num[24:0]) * inv_a;
    assign rlx = $signed(LX[24:0]) * $signed(rx_s4[17:0]);
    assign rly = $signed(LY[24:0]) * $signed(ry_s4[17:0]);
    assign rlz = $signed(LZ[24:0]) * $signed(rz_s4[17:0]);
    assign olx = $signed(LX[24:0]) * $signed(ox[23:6]);
    assign oly = $signed(LY[24:0]) * $signed(oy[23:6]);
    assign olz = $signed(LZ[24:0]) * $signed(oz[23:6]);
    assign r_sum   = shade * 15 + $signed({16'd0, bayer, 12'd0});
    assign g_sum   = shade * 3  + $signed({16'd0, bayer, 12'd0});
    assign red_col = {4'(r_sum >>> 16), 2'b00, 2'(g_sum >>> 16), 2'b00, 2'(g_sum >>> 16)};
    assign sky_y = (ry_d < 0) ? 32'sd0 : 32'(ry_d);
    assign sky_sum = sky_y + $signed({19'd0, bayer_d, 9'd0});
    assign k_m = (sky_sum >= 32'sd57344) ? 4'd7 : 4'(sky_sum >>> 13);
    assign sky_col = {4'd10 - k_m, 4'd13 - k_m, 4'hF};
    assign rl_sq = $signed(rl[24:0]) * $signed(rl[17:0]);
    assign glint = (rl > 0) && (32'(rl_sq >>> 16) >= a_d - (a_d >>> 5));
    assign bxx = $signed(bx_r[24:0]) * $signed(bx_r[23:6]);
    assign bzz = $signed(bz_r[24:0]) * $signed(bz_r[23:6]);
    assign mm =  $signed(m_r[24:0]) * $signed(m_r[23:6]);
    assign cc_b = 32'(bxx >>> 10) + 32'(bzz >>> 10);
    assign far_b = (bx_r > 32'sh0010_0000) || (bx_r < -32'sh0010_0000) ||
               (bz_r > 32'sh0010_0000) || (bz_r < -32'sh0010_0000);
    assign shadow_b = !far_b && m_r[31] &&
                  (32'(mm >>> 10) >= cc_b + (cc_b <<< 1));
    assign fog_m = (s[31:16] > 16'd40) ? 5'd16 :
               (s[31:16] > 16'd24) ? 5'(s[31:16] - 16'd24) : 5'd0;

    assign p_r = red_col_d[11:8] * ball_r;
    assign p_g = red_col_d[11:8] * ball_g;
    assign p_b = red_col_d[11:8] * ball_b;



    //bayer matrix

    always_comb begin
        case ({y_q, x_q})
            4'h0: bayer = 4'd0;   4'h1: bayer = 4'd8;   4'h2: bayer = 4'd2;   4'h3: bayer = 4'd10;
            4'h4: bayer = 4'd12;  4'h5: bayer = 4'd4;   4'h6: bayer = 4'd14;  4'h7: bayer = 4'd6;
            4'h8: bayer = 4'd3;   4'h9: bayer = 4'd11;  4'hA: bayer = 4'd1;   4'hB: bayer = 4'd9;
            4'hC: bayer = 4'd15;  4'hD: bayer = 4'd7;   4'hE: bayer = 4'd13;  default: bayer = 4'd5;
        endcase
    end


    initial for (int i = 0; i < 256; i++) inv_rom[i] = 8388608 / (2*i + 1);


    div_pipe u_div (.clk(clk), .num(num), .den(den), .quot(s));

    isqrt_pipe u_rsqrt (.clk(clk), .x(disc[31] ? 48'd0 : {disc, 16'd0}), .root_out(root));

    delay_line #(.W(1), .N(48)) d_sky (.clk(clk), .d(sky), .q(sky_d));
    delay_line #(.W(32), .N(48)) d_nx (.clk(clk), .d(nx_s3 + CX), .q(nx_d));
    delay_line #(.W(32), .N(48)) d_nz (.clk(clk), .d(nz_s3 + CZ), .q(nz_d));
    delay_line #(.W(32), .N(48)) d_rx (.clk(clk), .d(rx),         .q(rx_d));
    delay_line #(.W(32), .N(48)) d_rz (.clk(clk), .d(rz),         .q(rz_d));
    delay_line #(.W(32), .N(4)) d_a (.clk(clk), .d(a), .q(a_d));
    delay_line #(.W(1), .N(48)) d_red (.clk(clk), .d(red_hit), .q(red_w));
    delay_line #(.W(32), .N(24)) d_b  (.clk(clk), .d(b_s6), .q(b_d));
    delay_line #(.W(8),  .N(29)) d_ai (.clk(clk), .d(a[17:10]), .q(a_idx));
    delay_line #(.W(32), .N(27)) d_rl (.clk(clk), .d(rl), .q(rl_d));
    delay_line #(.W(32), .N(27)) d_ol (.clk(clk), .d(ol), .q(ol_d));
    delay_line #(.W(12), .N(19)) d_rc (.clk(clk), .d(red_col), .q(red_col_d));
    delay_line #(.W(4), .N(35)) d_pos (.clk(clk), .d({y_lo, x_lo}), .q({y_q, x_q}));
    delay_line #(.W(18), .N(51)) d_ry (.clk(clk), .d(ry[17:0]), .q(ry_d));
    delay_line #(.W(4),  .N(19)) d_by (.clk(clk), .d(bayer),    .q(bayer_d));
    delay_line #(.W(1),  .N(49)) d_gl (.clk(clk), .d(glint),    .q(glint_w));
    delay_line #(.W(5), .N(3)) d_fog (.clk(clk), .d(fog_m), .q(fog_md));

    always_ff  @(posedge clk) begin
        
        //stage 1: normal vector components
        nx <= 32'(px >>> 16) - CX;
        ny <= 32'(py >>> 16);
        nz <= -t - CZ;
        a <= 32'(uu >>> 16) + 32'(vv >>> 16) + 32'sh0001_0000;
        u_s1 <= u;
        v_s1 <= v;

        //stage 2: calculate dot product (dn)
        dn <= 32'(unx >>> 16) + 32'(vny >>> 16) - nz;
        u_s2 <= u_s1;
        v_s2 <= v_s1;
        nx_s2 <= nx;
        ny_s2 <= ny;
        nz_s2 <= nz;

        //stage 3: calculate reflection ray r
        rx <= u_s2 - 32'(dnnx >>> 16);
        ry <= v_s2 - 32'(dnny >>> 16);
        rz <= -32'sh0001_0000 - 32'(dnnz >>> 16);
        ny_s3 <= ny_s2;
        nx_s3 <= nx_s2;
        nz_s3 <= nz_s2;

        //stage 4 (div)
        sky_q <= sky_d;
        sky_w <= sky_q;
        ox <= nx_s3 + CX - CX0;
        oy <= ny_s3;
        oz <= nz_s3 + CZ - CZ0;
        rx_s4 <= rx;
        ry_s4 <= ry;
        rz_s4 <= rz;

        //stage 5: calc qx and qz (technically stage 53 lol)
        qx <= 32'(srx >>> 16) + nx_d;
        qz <= 32'(srz >>> 16) + nz_d;
        b <= 32'(rox >>> 16) + 32'(roy >>> 16) + 32'(roz >>> 16);
        c <= 32'(oox >>> 14) + 32'(ooy >>> 14) + 32'(ooz >>> 14) - 32'sh0001_0000;
        
        //stage 6
        wx <= 32'(xcos >>> 16) + 32'(zsin >>> 16) + EX;
        wz <= 32'(zcos >>> 16) - 32'(xsin >>> 16) + EZ;
        bb <= 32'(b_sq >>> 14);
        ac <= 32'(a_c >>> 14);
        b_s6 <= b;

        //stage 7
        sx <= qx - CX0;
        sz <= qz - CZ0;
        h <= 32'(hx >>> 10) +  32'(hz >>> 10) - LY;
        cc <= 32'(sxx >>> 10) + 32'(szz >>> 10);
        too_far_r <= too_far;
        wx_r      <= wx;
        wz_r      <= wz;
        sky_r     <= sky_w;
        ndl <= ol_d + 32'(s_rl >>> 16);
        s_num <= -b_d - $signed({8'd0, root});
        inv_a <= inv_rom[a_idx];
        s_red <= 32'(s_inv >>> 16);
        rl <= 32'(rlx >>> 16) + 32'(rly >>> 16) + 32'(rlz >>> 16);
        ol <= 32'(olx >>> 10) + 32'(oly >>> 10) + 32'(olz >>> 10);
        diff  <= (ndl < 0) ? 32'sd0 : (ndl > 32'sd65536) ? 32'sd65536 : ndl;
        shade <= 32'sd9830 + 32'(shade_full >>> 16);
        bx_r <= wx + 32'sd163840;
        bz_r <= wz + 32'sd262144;
        m_r <= wz - wx + 32'sd32768;

        //output
        if (red_w)
            color <= {p_r[7:4], p_g[7:4], p_b[7:4]};
        else if (glint_w)
            color <= 12'hFFF;
        else if (sky_r)
            color <= sky_col;
        else if ({1'b0, bayer_d} < fog_md)
            color <= 12'hADF;
        else if (shadow || shadow_b) 
            color <= tile_dark ? 12'h111 : 12'h666;
        else 
            color <= tile_dark ? 12'h333 : 12'hDDD;

    end

endmodule