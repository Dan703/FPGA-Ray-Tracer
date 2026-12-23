# FPGA-Ray-Tracer
A fully pipelined FPGA ray tracer implemented in SystemVerilog, featuring a 137-stage hardware pipeline and fixed-point arithmetic.

## Demo Video

[FPGA Ray Tracer Demo: ]((https://youtu.be/q5RRcpMFkrY))


![](rendered_output/images/showcase_img7.jpg)



## Features

- A matte sphere and a mirror sphere over an infinite checkerboard floor
- The mirror reflects the sky, the floor, the floor shadows and the other sphere (with shading)
- Diffuse and ambient lighting, hard shadows and a glint on the mirror
- Sky gradient, horizon fade and ordered (Bayer) dithering to make the most of 12-bit color
- 8 mirror tints and 8 ball colors, chosen with the board's switches
- Keyboard camera control, collision with the spheres and an idle auto-orbit

## How ray tracing works here

For each pixel, a ray leaves the camera. The hardware finds what it hits first (a sphere, the floor or the sky) and works out a color. If it hits the mirror, the ray is reflected once and traced again.

For a ray direction $\mathbf{d} = (u, v, -1)$ and a sphere of radius 1 centered at $\mathbf{C}$, the hit distance $t$ solves

$$a t^2 - 2(\mathbf{d}\cdot\mathbf{C})\,t + (\mathbf{C}\cdot\mathbf{C} - 1) = 0, \qquad a = \mathbf{d}\cdot\mathbf{d}$$

The surface normal at the hit point is $\mathbf{n} = t\mathbf{d} - \mathbf{C}$, and the reflected ray is

$$\mathbf{r} = \mathbf{d} - 2(\mathbf{d}\cdot\mathbf{n})\,\mathbf{n}$$

## Architecture

```
PS/2 keyboard -> MicroBlaze (camera, per-frame scene values)
                      |
VGA timing -> rt_row -> rt_pixel (matte sphere) -+
                     -> rt_pixel (mirror sphere) +-> nearest hit -> tint -> VGA
                                   |             |
                                   +-> rt_reflect+
```

The split between software and hardware is the key idea. Anything that changes **once per frame** (camera position, rotation, sphere positions relative to the camera) is computed in C on the MicroBlaze. Anything that changes **every pixel** is computed in hardware.

| Module | Job |
|---|---|
| `top` | Connects everything, picks the nearer sphere, applies colors, aligns sync signals |
| `rt_row` | Computes values shared by a whole scanline, such as the floor distance and sky color |
| `rt_pixel` | Sphere intersection, floor, shading and shadows. One copy per sphere |
| `rt_reflect` | Reflected ray, what it hits, and that surface's color |
| `div_pipe`, `isqrt_pipe` | Pipelined divider and square root |
| `seq_divider` | Multi-cycle divider for per-row work |
| `delay_line` | Keeps values from the same pixel lined up |
| `vga_controller` | 640×480 timing |
| `ps2_rx`, `kb_keys` | Keyboard input |

## The pipeline

The pixel clock is 25 MHz, and the pipeline accepts a new pixel on **every clock**. A pixel takes 137 clocks to come out the other end:

- **82 clocks** in `rt_pixel` to find the sphere hit and shade it
- **55 clocks** in `rt_reflect` to follow the bounce

The sync signals are delayed by the same amount, so the picture lands in the right place.

Inside `rt_reflect`:

1. Surface normal at the hit point
2. Dot product $\mathbf{d}\cdot\mathbf{n}$
3. Reflected ray $\mathbf{r}$
4. Divide to find where $\mathbf{r}$ meets the floor. In parallel, test it against the other sphere and shade that hit
5. Floor point, world coordinates, shadow test and final color

Waiting on the divider leaves plenty of time for the second sphere test, so it adds no latency. It uses a small reciprocal ROM instead of a second divider.

## Fixed-point math

There is no floating point in the hardware. Values are mostly **Q16.16**: 16 integer bits and 16 fraction bits.

The FPGA has only 90 DSP slices, and each multiplies $25 \times 18$ bits. A plain 32×32 multiply uses several. Narrowing operands to fit one slice, based on each signal's actual range, was the main optimization. An early round of this took DSP usage from **71% to 54%**, which made room for the second sphere and the mirror.

Other savings:

- Constant multiplies are kept in LUTs with `(* use_dsp = "no" *)`
- The second sphere's per-frame values are derived from the first with adds and shifts
- The mirror sphere's shadow is tested in world space, where the light and sphere never move

## Controls

| Input | Action |
|---|---|
| W / S | Move forward / back |
| A / D | Strafe left / right |
| Left, Right or Q, E | Turn |
| No key for about 5 s | Auto-orbit |
| SW0–SW2 | Mirror tint: silver, gold, copper, blue, emerald, rose, violet, gunmetal |
| SW3–SW5 | Ball color: red, orange, yellow, green, cyan, blue, purple, white |
| BTNC | Reset |

LEDs 0–9 show the pressed keys and LEDs 10–15 count frames.

## Building it

1. Open the project in Vivado and generate the bitstream.
2. Export the hardware (including the bitstream) to Vitis.
3. Build the C application for the MicroBlaze.
4. Program the board, connect a VGA monitor and a USB keyboard to the Basys 3, and run.

## Results

| Resource | Used | Available |
|---|---|---|
| LUTs | 16,450 | 20,800 |
| Flip-flops | 17,280 | 41,600 |
| DSP48E1 | 88 | 90 |
| Block RAM (36 Kb) | 16.5 | 50 |

Worst negative slack: 10.335 ns

## Limitations and next steps

- Reflections bounce once, and only one sphere is a mirror
- The spheres don't cast shadows on each other
- Each sphere has its own hardware, so adding more doesn't scale

A version 2 would share one intersection unit across many spheres and bounces, using a faster clock and a framebuffer.
