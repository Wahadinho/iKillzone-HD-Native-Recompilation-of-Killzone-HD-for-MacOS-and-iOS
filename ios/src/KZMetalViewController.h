#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/CAMetalLayer.h>

@interface KZMetalHostView : UIView
@property (nonatomic, readonly) CAMetalLayer *metalLayer;
@end

@interface KZTouchOverlayView : UIView
@end

@interface KZMetalViewController : UIViewController
@property (nonatomic, strong) KZMetalHostView *metalHostView;
@property (nonatomic, strong) KZTouchOverlayView *touchOverlay;
- (void)showMissingFilesAlert:(NSString *)docsPath;
@end

#ifdef __cplusplus
extern "C" {
#endif
void kz_ios_register_metal_layer(void *ca_metal_layer, uint32_t width_px, uint32_t height_px);
void kz_ios_update_drawable_size(uint32_t width_px, uint32_t height_px);
#ifdef __cplusplus
}
#endif
