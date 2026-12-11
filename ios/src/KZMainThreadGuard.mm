#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@implementation UIApplication (KZMainThreadGuard)

+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = [UIApplication class];
        SEL origSel = @selector(setIdleTimerDisabled:);
        SEL swizSel = @selector(kz_setIdleTimerDisabled:);
        Method origMethod = class_getInstanceMethod(cls, origSel);
        Method swizMethod = class_getInstanceMethod(cls, swizSel);
        if (origMethod && swizMethod) {
            method_exchangeImplementations(origMethod, swizMethod);
        }
    });
}

- (void)kz_setIdleTimerDisabled:(BOOL)disabled {
    if ([NSThread isMainThread]) {
        [self kz_setIdleTimerDisabled:disabled];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self kz_setIdleTimerDisabled:disabled];
        });
    }
}

@end
