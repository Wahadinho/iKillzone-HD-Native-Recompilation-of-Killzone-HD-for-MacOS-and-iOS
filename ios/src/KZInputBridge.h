#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t buttons;
    uint8_t  lx, ly;
    uint8_t  rx, ry;
    uint8_t  l2, r2;
} KZTouchPadState;

void kz_ios_get_touch_pad(KZTouchPadState* out);
void kz_ios_set_touch_stick(int stick_idx, float nx, float ny);
void kz_ios_add_raw_aim(float dx, float dy, float sensitivity);
void kz_ios_consume_raw_aim(int* out_dx, int* out_dy);
void kz_ios_set_touch_button(uint32_t mask, int pressed);

#ifdef __cplusplus
}
#endif
