#include "KZInputBridge.h"
#include <stdatomic.h>

static _Atomic uint32_t g_buttons = 0;
static _Atomic uint8_t  g_lx = 128, g_ly = 128;
static _Atomic uint8_t  g_rx = 128, g_ry = 128;
static _Atomic uint8_t  g_l2 = 0,   g_r2 = 0;
static _Atomic int      g_raw_dx = 0;
static _Atomic int      g_raw_dy = 0;

static uint8_t clamp_axis(float v) {
    if (v < -1.0f) v = -1.0f;
    if (v >  1.0f) v =  1.0f;
    int iv = (int)((v * 127.0f) + 128.0f);
    if (iv < 0) iv = 0;
    if (iv > 255) iv = 255;
    return (uint8_t)iv;
}

void kz_ios_set_touch_stick(int stick_idx, float nx, float ny) {
    if (stick_idx == 0) {
        atomic_store(&g_lx, clamp_axis(nx));
        atomic_store(&g_ly, clamp_axis(ny));
    } else {
        atomic_store(&g_rx, clamp_axis(nx));
        atomic_store(&g_ry, clamp_axis(ny));
    }
}

void kz_ios_add_raw_aim(float dx, float dy, float sensitivity) {
    static float s_rem_x = 0.0f;
    static float s_rem_y = 0.0f;
    float fx = s_rem_x + dx * sensitivity * 2.2f;
    float fy = s_rem_y + dy * sensitivity * 2.2f;
    int idx = (int)fx;
    int idy = (int)fy;
    s_rem_x = fx - (float)idx;
    s_rem_y = fy - (float)idy;
    if (idx != 0) atomic_fetch_add(&g_raw_dx, idx);
    if (idy != 0) atomic_fetch_add(&g_raw_dy, idy);
}

void kz_ios_consume_raw_aim(int* out_dx, int* out_dy) {
    int dx = atomic_exchange(&g_raw_dx, 0);
    int dy = atomic_exchange(&g_raw_dy, 0);
    if (out_dx) *out_dx += dx;
    if (out_dy) *out_dy += dy;
}

void kz_ios_set_touch_button(uint32_t mask, int pressed) {
    if (pressed) atomic_fetch_or(&g_buttons, mask);
    else atomic_fetch_and(&g_buttons, ~mask);
}

void kz_ios_get_touch_pad(KZTouchPadState* out) {
    if (!out) return;
    out->buttons = atomic_load(&g_buttons);
    out->lx = atomic_load(&g_lx);
    out->ly = atomic_load(&g_ly);
    out->rx = atomic_load(&g_rx);
    out->ry = atomic_load(&g_ry);
    out->l2 = atomic_load(&g_l2);
    out->r2 = atomic_load(&g_r2);
}
