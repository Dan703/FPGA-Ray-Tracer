#include <stdint.h>
#include <math.h>
#include "xil_printf.h"

#define RT_BASE 0x44A00000u   // rt_regs_0 base address from the Address Editor

#define REG_CX      0
#define REG_CZ      1
#define REG_CPRIME  2
#define REG_LX      3
#define REG_LY      4
#define REG_LZ      5
#define REG_NEG_CL  6
#define REG_COS     7
#define REG_SIN     8
#define REG_EX      9
#define REG_EZ      10
#define REG_KEYS    12
#define REG_FRAME   13

#define KEY_W     (1u << 0)
#define KEY_A     (1u << 1)
#define KEY_S     (1u << 2)
#define KEY_D     (1u << 3)
#define KEY_Q     (1u << 4)
#define KEY_E     (1u << 5)
#define KEY_LEFT  (1u << 6)
#define KEY_RIGHT (1u << 7)

static volatile uint32_t *const rt = (volatile uint32_t *)RT_BASE;

static int32_t to_fx(float f)
{
    return (int32_t)(f * 65536.0f + (f >= 0.0f ? 0.5f : -0.5f));
}

int main(void)
{
    const float sphere_x = 0.0f, sphere_z = -3.0f;   // sphere center in the world (y = 0, r = 1)
    const float k = 0.57735027f;
    const float light_x = -k, light_y = k, light_z = k;

    const float dt         = 1.0f / 60.0f;
    const float move_speed = 2.0f;    // units per second
    const float turn_speed = 1.5f;    // radians per second
    const float min_dist   = 1.3f;    // keep the camera outside the sphere

    float cam_x = 0.0f, cam_z = 0.0f, yaw = 0.0f;
    uint32_t last_frame = rt[REG_FRAME];
    uint32_t last_keys  = 0;

    int idle  = 0;

    xil_printf("ray tracer camera running\r\n");

    while (1) {
        uint32_t frame;
        do {
            frame = rt[REG_FRAME];
        } while (frame == last_frame);
        last_frame = frame;

        uint32_t keys = rt[REG_KEYS];
        if (keys != last_keys) {
            xil_printf("keys = 0x%03x\r\n", keys);
            last_keys = keys;
        }

        if (keys & (KEY_LEFT | KEY_Q))  yaw += turn_speed * dt;
        if (keys & (KEY_RIGHT | KEY_E)) yaw -= turn_speed * dt;

        idle = keys ? 0 : idle + 1;
        
        if (idle > 300) {                        // about 5 s with no keys
            yaw += 0.4f * dt;
            cam_x = -1.25f + 4.0f * sinf(yaw);   // circle between the two spheres
            cam_z = -3.5f  + 4.0f * cosf(yaw);   // always facing the middle
        }
        
        float c = cosf(yaw), s = sinf(yaw);

        float fwd_x = -s, fwd_z = -c;     // camera forward in the world
        float rgt_x =  c, rgt_z = -s;     // camera right in the world

        float move_x = 0.0f, move_z = 0.0f;
        if (keys & KEY_W) { move_x += fwd_x; move_z += fwd_z; }
        if (keys & KEY_S) { move_x -= fwd_x; move_z -= fwd_z; }
        if (keys & KEY_D) { move_x += rgt_x; move_z += rgt_z; }
        if (keys & KEY_A) { move_x -= rgt_x; move_z -= rgt_z; }

        float new_x = cam_x + move_x * move_speed * dt;
        float new_z = cam_z + move_z * move_speed * dt;
        float ddx = new_x - sphere_x, ddz = new_z - sphere_z;
        float bx = new_x - (sphere_x - 2.5f), bz = new_z - (sphere_z - 1.0f);   
             
        if (ddx * ddx + ddz * ddz > min_dist * min_dist && bx * bx + bz * bz > min_dist * min_dist) {
            cam_x = new_x;
            cam_z = new_z;
        }

        // world -> camera space: rotate by -yaw around the camera
        float rel_x = sphere_x - cam_x, rel_z = sphere_z - cam_z;
        float cx = rel_x * c - rel_z * s;
        float cz = rel_x * s + rel_z * c;

        float lx = light_x * c - light_z * s;
        float lz = light_x * s + light_z * c;

        float cprime = cx * cx + cz * cz - 1.0f;
        float neg_cl = -(cx * lx + cz * lz);

        rt[REG_CX]     = (uint32_t)to_fx(cx);
        rt[REG_CZ]     = (uint32_t)to_fx(cz);
        rt[REG_CPRIME] = (uint32_t)to_fx(cprime);
        rt[REG_LX]     = (uint32_t)to_fx(lx);
        rt[REG_LY]     = (uint32_t)to_fx(light_y);
        rt[REG_LZ]     = (uint32_t)to_fx(lz);
        rt[REG_NEG_CL] = (uint32_t)to_fx(neg_cl);
        rt[REG_COS]    = (uint32_t)to_fx(c);
        rt[REG_SIN]    = (uint32_t)to_fx(s);
        rt[REG_EX]     = (uint32_t)to_fx(cam_x);
        rt[REG_EZ]     = (uint32_t)to_fx(cam_z);
    }

    return 0;
}