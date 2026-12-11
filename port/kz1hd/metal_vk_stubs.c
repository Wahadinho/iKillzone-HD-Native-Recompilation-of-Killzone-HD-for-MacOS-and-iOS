#include <stdint.h>
#include <stddef.h>
#include <string.h>

extern void kz_ios_apply_drawable_size(uint32_t w, uint32_t h);

static uint32_t g_kz_disp_w   = 1180;
static uint32_t g_kz_disp_h   = 820;
static float    g_kz_aspect   = 0.0f;
static int      g_kz_stretch  = 0;
static float    g_kz_scale    = 1.0f;
static int      g_kz_fit      = 1;
static int      g_kz_metalfx  = 1;
static int      g_kz_aniso    = 0;
static int      g_kz_aa       = 1;
static int      g_kz_glow     = 0;

void kz_ios_get_display_cfg(uint32_t* w, uint32_t* h, float* aspect, int* fit, int* stretch) {
    if (w) *w = g_kz_disp_w;
    if (h) *h = g_kz_disp_h;
    if (aspect) *aspect = g_kz_aspect;
    if (fit) *fit = g_kz_fit;
    if (stretch) *stretch = g_kz_stretch;
}

int kz_ios_get_metalfx(void) { return g_kz_metalfx; }
int kz_ios_get_aniso(void)   { return g_kz_aniso; }
int kz_ios_get_aa(void)      { return g_kz_aa; }
float kz_ios_get_glow(void)  { return (float)g_kz_glow / 256.0f; }

void kz_ios_get_render_scale(float* sx, float* sy) {
    float sc = g_kz_scale;
    if (sc < 0.5f) sc = 0.5f;
    if (sc > 2.0f) sc = 2.0f;
    if (sx) *sx = sc;
    if (sy) *sy = sc;
}

int rsx_vulkan_display_sizes(int* out, int max) {
    static const int modes[][2] = {
        {2732, 2048}, {2556, 1179}, {2360, 1640},
        {1770, 1230}, {1280, 720},  {1180, 820}
    };
    int n = (int)(sizeof(modes) / sizeof(modes[0]));
    if (n > max) n = max;
    if (out && n > 0) memcpy(out, modes, (size_t)n * sizeof(modes[0]));
    return n;
}
int  rsx_vulkan_mlaa_available(void) { return 1; }
int  rsx_vulkan_output_size(int* w, int* h) {
    if (w) *w = (int)g_kz_disp_w;
    if (h) *h = (int)g_kz_disp_h;
    return (g_kz_disp_w > 0 && g_kz_disp_h > 0) ? 1 : 0;
}
int  rsx_vulkan_reflex_available(void) { return 0; }
void rsx_vulkan_set_aniso(int v) { g_kz_aniso = v; }
void rsx_vulkan_set_aspect(float v) { g_kz_aspect = (v >= 1.0f && v <= 4.0f) ? v : 0.0f; }
void rsx_vulkan_set_display(const char* mode, int w, int h, int refresh) {
    (void)mode; (void)refresh;
    if (w > 0 && h > 0) {
        g_kz_disp_w = (uint32_t)w;
        g_kz_disp_h = (uint32_t)h;
        kz_ios_apply_drawable_size(g_kz_disp_w, g_kz_disp_h);
    }
}
void rsx_vulkan_set_fit(int v) { g_kz_fit = v ? 1 : 0; }
void rsx_vulkan_set_fsr(int on, float sharpness) { (void)sharpness; g_kz_metalfx = on ? 1 : 0; }
void rsx_vulkan_set_glow_strength(int v) { g_kz_glow = (v < 0) ? 0 : (v > 256 ? 256 : v); }
void rsx_vulkan_set_mlaa(int v) { g_kz_aa = (v < 0) ? 0 : (v > 3 ? 3 : v); }
void rsx_vulkan_set_motion_blur(int v) { (void)v; }
void rsx_vulkan_set_overlay(int id, const void* rgba, int w, int h, float x, float y, float sw, float sh, float alpha) {
    (void)id; (void)rgba; (void)w; (void)h; (void)x; (void)y; (void)sw; (void)sh; (void)alpha;
}
void rsx_vulkan_set_present(const char* mode) { (void)mode; }
void rsx_vulkan_set_reflex(int v) { (void)v; }
void rsx_vulkan_set_scale(float v) { if (v >= 0.25f && v <= 4.0f) g_kz_scale = v; }
void rsx_vulkan_set_stretch(int v) { g_kz_stretch = v ? 1 : 0; }
void rsx_vulkan_set_temporal(int mode, float sharp) { (void)mode; (void)sharp; }
void rsx_vulkan_set_window_identity(const char* title, const char* app_id) { (void)title; (void)app_id; }
int  rsx_vulkan_temporal_active(void) { return 0; }
int  rsx_vulkan_temporal_built(void) { return 0; }
int  rsx_vulkan_temporal_live(int mode) { (void)mode; return 0; }
size_t rsx_vulkan_breadcrumbs(char* buf, size_t cap) { if (buf && cap) buf[0] = 0; return 0; }
