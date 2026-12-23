`timescale 1ns / 1ps
module top (
    input  logic       clk,        // 100 MHz board clock
    input  logic       btnC,       // reset
    input  logic [5:0]  sw,
    input  logic       PS2Clk,
    input  logic       PS2Data,
    input  logic       RsRx,
    output logic       RsTx,
    output logic [3:0] vgaRed,
    output logic [3:0] vgaGreen,
    output logic [3:0] vgaBlue,
    output logic       Hsync,
    output logic       Vsync,
    output logic [15:0] led
);
    logic       pix_ce, hs, vs, active, frame_start;
    logic [9:0] x, y;
    logic signed [31:0] t_floor;
    logic               is_floor;
    logic [11:0]        sky_color;
    logic [11:0]        color0, color1, pixel;
    logic               hit0, hit1;
    logic signed [31:0] t0, t1;
    logic signed [31:0] v_row, v_sq, v_cy;
    logic [4:0] tr, tg, tb;                  // metal tint, 16 = full
    logic [4:0] ball_r, ball_g, ball_b;      // matte ball color
    logic [7:0] m_r, m_g, m_b;
    logic [7:0] r_mul, g_mul, b_mul;


    localparam int LAT = 137;       // rt_pixel + rt_reflect latency
    logic [LAT-1:0] hs_d, vs_d, act_d;

    logic clk_pix, locked, rst;

    clk_wiz_0 clkgen (
        .clk_in1 (clk),
        .reset   (btnC),
        .clk_out1(clk_pix),
        .locked  (locked)
    );

    logic [31:0] frame_count;
    logic [9:0]  keys;
    assign rst = btnC | ~locked;
    assign led = {frame_count[5:0], keys};

    // ---------------- keyboard ----------------
    logic [7:0] kb_code;
    logic       kb_valid;

    ps2_rx kb_rx (
        .clk(clk_pix), .rst(rst),
        .ps2_clk(PS2Clk), .ps2_data(PS2Data),
        .code(kb_code), .valid(kb_valid)
    );

    kb_keys kb_state (
        .clk(clk_pix), .rst(rst),
        .code(kb_code), .valid(kb_valid),
        .keys(keys)
    );

    // ---------------- MicroBlaze ----------------
    logic [31:0] cx_b, cz_b, cprime_b, lx_b, ly_b, lz_b, neg_cl_b, cos_b, sin_b, ex_b, ez_b;

    bd1_wrapper mb (
        .Clk            (clk_pix),
        .reset_rtl_0    (btnC),
        .dcm_locked_0   (locked),
        .uart_rtl_0_rxd (RsRx),
        .uart_rtl_0_txd (RsTx),
        .keys_0         (keys),
        .frame_count_0  (frame_count),
        .cx_0           (cx_b),
        .cz_0           (cz_b),
        .cprime_0       (cprime_b),
        .lx_0           (lx_b),
        .ly_0           (ly_b),
        .lz_0           (lz_b),
        .neg_cl_0       (neg_cl_b),
        .cos_t_0        (cos_b),
        .sin_t_0        (sin_b),
        .ex_0           (ex_b),
        .ez_0           (ez_b)
    );

    // ---------------- scene registers, updated at the start of vblank ----------------
    logic signed [31:0] CX = 0, CZ = -32'sh0003_0000, CPRIME = 32'sh0008_0000;
    logic signed [31:0] LX = -32'sd37837, LY = 32'sd37837, LZ = 32'sd37837, NEG_CL = 32'sd113512;
    logic signed [31:0] COS = 32'sh0001_0000, SIN = 0, EX = 0, EZ = 0;

    always_ff @(posedge clk_pix) begin
        if (rst) begin
            frame_count <= '0;
        end else if (pix_ce && y == 10'd480 && x == 10'd0) begin
            frame_count <= frame_count + 32'd1;
            CX     <= cx_b;
            CZ     <= cz_b;
            CPRIME <= cprime_b;
            LX     <= lx_b;
            LY     <= ly_b;
            LZ     <= lz_b;
            NEG_CL <= neg_cl_b;
            COS    <= cos_b;
            SIN    <= sin_b;
            EX     <= ex_b;
            EZ     <= ez_b;
        end
    end

    // ---------------- sphere 1 (matte blue) ----------------
    // Sphere 0 is at world (0, -3). Sphere 1 is offset by (+2.5, -1), so it sits at (2.5, -4).
    // Its values follow from sphere 0's using only constant adds and shifts (no DSPs).
    // If you move either sphere, update these constants and the C collision check.
    logic signed [31:0] CX1, CZ1, CPRIME1, NEG_CL1;
    always_ff @(posedge clk_pix) begin
        CX1     <= CX - (COS <<< 1) - (COS >>> 1) + SIN;       // CX - 2.5 cos + sin
        CZ1     <= CZ - (SIN <<< 1) - (SIN >>> 1) - COS;       // CZ - 2.5 sin - cos
        CPRIME1 <= CPRIME + (EX <<< 2) + EX + (EZ <<< 1) + 32'sd868352;   // + 5 EX + 2 EZ + 13.25
        NEG_CL1 <= NEG_CL - 32'sd56756;                         // - 1.5 k                      // + 3.5 k
    end

    // ---------------- video ----------------
    rt_row row (
        .clk(clk_pix), .rst(rst), .pix_ce(pix_ce),
        .drawX(x), .drawY(y),
        .t_floor(t_floor), .is_floor(is_floor), .sky_color(sky_color),
        .v_row(v_row), .v_sq(v_sq), .v_cy(v_cy)
    );

    vga_controller vga (
        .clk(clk_pix), .rst(rst),
        .pix_ce(pix_ce), .hsync(hs), .vsync(vs), .active(active),
        .drawX(x), .drawY(y), .frame_start(frame_start)
    );

    // one pipeline per sphere, both at full 640x480
    rt_pixel pix0 (
        .clk(clk_pix), .pix_ce(pix_ce),
        .drawX(x), .drawY(y),
        .t_floor(t_floor), .is_floor(is_floor), .sky_color(sky_color),
        .v_row(v_row), .v_sq(v_sq), .v_cy(v_cy),
        .CX(CX), .CZ(CZ), .CPRIME(CPRIME),
        .LX(LX), .LY(LY), .LZ(LZ), .NEG_CL(NEG_CL),
        .COS(COS), .SIN(SIN), .EX(EX), .EZ(EZ),
        .sel(1'b0), .CX1(CX1), .CZ1(CZ1), .CPRIME1(CPRIME1), .NEG_CL1(NEG_CL1),
        .color(color0), .hit(hit0), .hit_t(t0)
    );

    rt_pixel pix1 (
        .clk(clk_pix), .pix_ce(pix_ce),
        .drawX(x), .drawY(y),
        .t_floor(t_floor), .is_floor(is_floor), .sky_color(sky_color),
        .v_row(v_row), .v_sq(v_sq), .v_cy(v_cy),
        .CX(CX), .CZ(CZ), .CPRIME(CPRIME),
        .LX(LX), .LY(LY), .LZ(LZ), .NEG_CL(NEG_CL),
        .COS(COS), .SIN(SIN), .EX(EX), .EZ(EZ),
        .sel(1'b1), .CX1(CX1), .CZ1(CZ1), .CPRIME1(CPRIME1), .NEG_CL1(NEG_CL1),
        .color(color1), .hit(hit1), .hit_t(t1)
    );

    // u, v for the pixel that is now leaving rt_pixel
    logic [9:0] x_d, y_d;
    delay_line #(.W(20), .N(82)) d_xy (.clk(clk_pix), .d({x, y}), .q({x_d, y_d}));

    (* use_dsp = "no" *) logic signed [31:0] u_hit, v_hit;
    assign u_hit = ($signed({1'b0, x_d}) - 11'sd320) * 32'sd205;
    assign v_hit = (11'sd240 - $signed({1'b0, y_d})) * 32'sd205;

    logic [11:0] refl, other, other_d, mirror;
    logic        red_wins, metal, metal_d;
    logic signed [31:0] unused_nx, unused_ny, unused_nz;

    always_comb begin
        case (sw[2:0])                       // {tr, tg, tb}
            3'd0: {tr, tg, tb} = {5'd13, 5'd13, 5'd14};   // silver
            3'd1: {tr, tg, tb} = {5'd16, 5'd13, 5'd6};    // gold
            3'd2: {tr, tg, tb} = {5'd15, 5'd10, 5'd8};    // copper
            3'd3: {tr, tg, tb} = {5'd8,  5'd11, 5'd16};   // blue
            3'd4: {tr, tg, tb} = {5'd8,  5'd15, 5'd10};   // emerald
            3'd5: {tr, tg, tb} = {5'd16, 5'd10, 5'd12};   // rose
            3'd6: {tr, tg, tb} = {5'd12, 5'd9,  5'd16};   // violet
            default: {tr, tg, tb} = {5'd9, 5'd9, 5'd10};  // gunmetal
        endcase
        case (sw[5:3])
            3'd0: {ball_r, ball_g, ball_b} = {5'd16, 5'd3,  5'd3};   // red
            3'd1: {ball_r, ball_g, ball_b} = {5'd16, 5'd9,  5'd0};   // orange
            3'd2: {ball_r, ball_g, ball_b} = {5'd16, 5'd15, 5'd2};   // yellow
            3'd3: {ball_r, ball_g, ball_b} = {5'd3,  5'd15, 5'd4};   // green
            3'd4: {ball_r, ball_g, ball_b} = {5'd2,  5'd14, 5'd15};  // cyan
            3'd5: {ball_r, ball_g, ball_b} = {5'd3,  5'd5,  5'd16};  // blue
            3'd6: {ball_r, ball_g, ball_b} = {5'd14, 5'd3,  5'd15};  // purple
            default: {ball_r, ball_g, ball_b} = {5'd15, 5'd15, 5'd15}; // white
        endcase
    end
    
    assign m_r = color0[11:8] * ball_r;
    assign m_g = color0[11:8] * ball_g;
    assign m_b = color0[11:8] * ball_b;
    
    rt_reflect refl1 (
        .clk(clk_pix), .t(t1), .u(u_hit[17:0]), .v(v_hit[17:0]),
        .CX(CX1), .CZ(CZ1), .CX0(CX), .CZ0(CZ), .LX(LX), .LY(LY), .LZ(LZ), .COS(COS), .SIN(SIN), .EX(EX), .EZ(EZ),
        .x_lo(x_d[1:0]), .y_lo(y_d[1:0]), .ball_r(ball_r), .ball_g(ball_g), .ball_b(ball_b),
        .nx(unused_nx), .ny(unused_ny), .nz(unused_nz), .color(refl)
    );

    assign red_wins = hit0 && (!hit1 || t0 <= t1);
    assign metal    = hit1 && !red_wins;
    assign other = red_wins ? {m_r[7:4], m_g[7:4], m_b[7:4]} : (color0 < color1 ? color0 : color1);

    delay_line #(.W(13), .N(55)) d_mix (.clk(clk_pix), .d({metal, other}), .q({metal_d, other_d}));

    // metal tint selected by sw[2:0]
    assign r_mul  = refl[11:8] * tr;
    assign g_mul  = refl[7:4]  * tg;
    assign b_mul  = refl[3:0]  * tb;
    assign mirror = {r_mul[7:4], g_mul[7:4], b_mul[7:4]};
    assign pixel  = metal_d ? mirror : other_d;

    always_ff @(posedge clk_pix) begin
        if (pix_ce) begin
            hs_d  <= {hs_d[LAT-2:0], hs};
            vs_d  <= {vs_d[LAT-2:0], vs};
            act_d <= {act_d[LAT-2:0], active};
            Hsync <= hs_d[LAT-1];
            Vsync <= vs_d[LAT-1];
            {vgaRed, vgaGreen, vgaBlue} <= act_d[LAT-1] ? pixel : 12'h000;
        end
    end
endmodule