#import <QuartzCore/CAMetalLayer.h>
#include "KZMetalViewController.h"
#include <atomic>

static void *g_ios_metal_layer = nullptr;
static std::atomic<uint32_t> g_ios_px_w{1280};
static std::atomic<uint32_t> g_ios_px_h{720};

extern "C" void kz_ios_register_metal_layer(void *ca_metal_layer, uint32_t width_px, uint32_t height_px) {
    g_ios_metal_layer = ca_metal_layer;
    g_ios_px_w.store(width_px);
    g_ios_px_h.store(height_px);
}

extern "C" void kz_ios_update_drawable_size(uint32_t width_px, uint32_t height_px) {
    g_ios_px_w.store(width_px);
    g_ios_px_h.store(height_px);
}

extern "C" void *kz_ios_get_metal_layer(uint32_t *out_w, uint32_t *out_h) {
    if (out_w) *out_w = g_ios_px_w.load();
    if (out_h) *out_h = g_ios_px_h.load();
    return g_ios_metal_layer;
}

extern "C" void kz_ios_apply_drawable_size(uint32_t w, uint32_t h) {
    if (!g_ios_metal_layer || w == 0 || h == 0) return;
    CAMetalLayer *layer = (__bridge CAMetalLayer *)g_ios_metal_layer;
    dispatch_async(dispatch_get_main_queue(), ^{
        layer.drawableSize = CGSizeMake((CGFloat)w, (CGFloat)h);
    });
}
