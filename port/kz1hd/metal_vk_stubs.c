#include <stdint.h>
#include <stddef.h>

void* rsx_vulkan_breadcrumbs(void) { return NULL; }
int rsx_vulkan_display_sizes(int* out, int max) { (void)out; (void)max; return 0; }
int rsx_vulkan_mlaa_available(void) { return 0; }
void rsx_vulkan_output_size(uint32_t* w, uint32_t* h) { if (w) *w = 1280; if (h) *h = 720; }
int rsx_vulkan_reflex_available(void) { return 0; }
void rsx_vulkan_set_aniso(int v) { (void)v; }
void rsx_vulkan_set_aspect(int v) { (void)v; }
void rsx_vulkan_set_display(int v) { (void)v; }
void rsx_vulkan_set_fit(int v) { (void)v; }
void rsx_vulkan_set_fsr(int v) { (void)v; }
void rsx_vulkan_set_glow_strength(float v) { (void)v; }
void rsx_vulkan_set_mlaa(int v) { (void)v; }
void rsx_vulkan_set_motion_blur(float v) { (void)v; }
void rsx_vulkan_set_overlay(const void* rgba, uint32_t w, uint32_t h, int x, int y) { (void)rgba;(void)w;(void)h;(void)x;(void)y; }
void rsx_vulkan_set_present(int v) { (void)v; }
void rsx_vulkan_set_reflex(int v) { (void)v; }
void rsx_vulkan_set_scale(float v) { (void)v; }
void rsx_vulkan_set_stretch(int v) { (void)v; }
void rsx_vulkan_set_temporal(int v) { (void)v; }
void rsx_vulkan_set_window_identity(const char* id, const void* icon, uint32_t w, uint32_t h) { (void)id;(void)icon;(void)w;(void)h; }
int rsx_vulkan_temporal_active(void) { return 0; }
int rsx_vulkan_temporal_built(void) { return 0; }
int rsx_vulkan_temporal_live(void) { return 0; }
