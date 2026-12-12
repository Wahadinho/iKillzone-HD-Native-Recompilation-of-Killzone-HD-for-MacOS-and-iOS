#include <stdint.h>
extern "C" void kz_ios_get_display_cfg(uint32_t* w, uint32_t* h, float* aspect, int* fit, int* stretch);
#import "KZMetalViewController.h"
#import <GameController/GameController.h>
#include "KZInputBridge.h"
#include <cmath>

enum {
    KZ_PAD_SELECT   = (1u << 0),
    KZ_PAD_L3       = (1u << 1),
    KZ_PAD_R3       = (1u << 2),
    KZ_PAD_START    = (1u << 3),
    KZ_PAD_UP       = (1u << 4),
    KZ_PAD_RIGHT    = (1u << 5),
    KZ_PAD_DOWN     = (1u << 6),
    KZ_PAD_LEFT     = (1u << 7),
    KZ_PAD_L2       = (1u << 8),
    KZ_PAD_R2       = (1u << 9),
    KZ_PAD_L1       = (1u << 10),
    KZ_PAD_R1       = (1u << 11),
    KZ_PAD_TRIANGLE = (1u << 12),
    KZ_PAD_CIRCLE   = (1u << 13),
    KZ_PAD_CROSS    = (1u << 14),
    KZ_PAD_SQUARE   = (1u << 15)
};

static UIImage *KZBulletIconImage(CGFloat sz) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz, sz), NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [[UIColor whiteColor] setFill];
    CGFloat cx = sz * 0.5, w = sz * 0.28, top = sz * 0.14, bot = sz * 0.84, bodyTop = sz * 0.42;
    CGContextMoveToPoint(ctx, cx, top);
    CGContextAddQuadCurveToPoint(ctx, cx + w * 0.5, top + sz * 0.12, cx + w * 0.5, bodyTop);
    CGContextAddLineToPoint(ctx, cx + w * 0.5, bot - sz * 0.08);
    CGContextAddLineToPoint(ctx, cx - w * 0.5, bot - sz * 0.08);
    CGContextAddLineToPoint(ctx, cx - w * 0.5, bodyTop);
    CGContextAddQuadCurveToPoint(ctx, cx - w * 0.5, top + sz * 0.12, cx, top);
    CGContextFillPath(ctx);
    CGContextFillRect(ctx, CGRectMake(cx - w * 0.54, bot - sz * 0.05, w * 1.08, sz * 0.06));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@implementation KZMetalHostView
+ (Class)layerClass { return [CAMetalLayer class]; }
- (CAMetalLayer *)metalLayer { return (CAMetalLayer *)self.layer; }
@end

@interface KZGlassButton : UIView
@property (nonatomic, copy) NSString *btnId;
@property (nonatomic, assign) uint32_t mask;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL editMode;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *highlightOverlay;
@end

@implementation KZGlassButton {
    CGPoint _dragStartCenter;
    CGPoint _dragStartTouch;
}

- (instancetype)initWithFrame:(CGRect)frame btnId:(NSString *)btnId symbolName:(NSString *)symbolName
                     fallback:(NSString *)fallback mask:(uint32_t)mask accent:(BOOL)accent {
    if ((self = [super initWithFrame:frame])) {
        _btnId = [btnId copy];
        _mask = mask;
        self.userInteractionEnabled = YES;
        self.multipleTouchEnabled = YES;
        self.layer.cornerRadius = frame.size.width * 0.5;
        self.clipsToBounds = YES;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.frame = self.bounds;
        _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _blurView.userInteractionEnabled = NO;
        [self addSubview:_blurView];

        _highlightOverlay = [[UIView alloc] initWithFrame:self.bounds];
        _highlightOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _highlightOverlay.backgroundColor = accent
            ? [UIColor colorWithRed:1.0 green:0.35 blue:0.22 alpha:0.22]
            : [UIColor colorWithWhite:1.0 alpha:0.08];
        _highlightOverlay.userInteractionEnabled = NO;
        [self addSubview:_highlightOverlay];

        self.layer.borderWidth = 1.25;
        self.layer.borderColor = accent
            ? [UIColor colorWithRed:1.0 green:0.48 blue:0.35 alpha:0.55].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;

        UIImage *sym = nil;
        if ([btnId isEqualToString:@"fire"]) sym = KZBulletIconImage(frame.size.width * 0.65);
        else if (symbolName) sym = [UIImage systemImageNamed:symbolName];

        if (sym) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:sym];
            iv.tintColor = [UIColor colorWithWhite:1.0 alpha:0.94];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            CGFloat pad = frame.size.width * 0.25;
            iv.frame = CGRectInset(self.bounds, pad, pad);
            iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:iv];
        } else {
            UILabel *lbl = [[UILabel alloc] initWithFrame:self.bounds];
            lbl.text = fallback;
            lbl.textAlignment = NSTextAlignmentCenter;
            lbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.94];
            lbl.font = [UIFont systemFontOfSize:(frame.size.width > 56 ? 14.0 : 12.0) weight:UIFontWeightSemibold];
            lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:lbl];
        }
    }
    return self;
}

- (void)setActive:(BOOL)active {
    if (_active != active && active) {
        UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [haptic impactOccurred];
    }
    _active = active;
    self.transform = active ? CGAffineTransformMakeScale(0.92, 0.92) : CGAffineTransformIdentity;
    _highlightOverlay.alpha = active ? 1.8 : 1.0;
    kz_ios_set_touch_button(self.mask, active ? 1 : 0);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self.superview];
    if (self.editMode) {
        _dragStartCenter = self.center;
        _dragStartTouch = p;
        return;
    }
    _dragStartTouch = p;
    self.active = YES;
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self.superview];
    if (self.editMode) {
        self.center = CGPointMake(_dragStartCenter.x + (p.x - _dragStartTouch.x),
                                  _dragStartCenter.y + (p.y - _dragStartTouch.y));
        return;
    }
    if (self.mask == KZ_PAD_R1 || self.mask == KZ_PAD_R2) {
        CGFloat dx = p.x - _dragStartTouch.x;
        CGFloat dy = p.y - _dragStartTouch.y;
        _dragStartTouch = p;
        float sens = [[NSUserDefaults standardUserDefaults] floatForKey:@"kz_touch_sens"];
        if (sens <= 0.05f) sens = 1.0f;
        kz_ios_add_raw_aim((float)dx, (float)dy, sens);
    }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.editMode) {
        [[NSUserDefaults standardUserDefaults] setObject:NSStringFromCGPoint(self.center)
                                                  forKey:[NSString stringWithFormat:@"kz_btn_pos_%@", self.btnId]];
        return;
    }
    self.active = NO;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if (!self.editMode) self.active = NO; }
- (void)handlePinch:(UIPinchGestureRecognizer *)gr {
    if (!self.editMode) return;
    if (gr.state == UIGestureRecognizerStateChanged || gr.state == UIGestureRecognizerStateEnded) {
        CGFloat cur = self.transform.a > 0.1 ? self.transform.a : 1.0;
        CGFloat next = fmin(1.8, fmax(0.6, cur * gr.scale));
        self.transform = CGAffineTransformMakeScale(next, next);
        gr.scale = 1.0;
        [[NSUserDefaults standardUserDefaults] setFloat:(float)next forKey:[NSString stringWithFormat:@"kz_btn_scale_%@", self.btnId]];
    }
}
@end


@interface KZDpadClusterView : UIView
@property (nonatomic, assign) BOOL editMode;
@end

@implementation KZDpadClusterView {
    CGPoint _dragStartCenter;
    CGPoint _dragStartTouch;
    uint32_t _activeMask;
    UIImageView *_arrows[4];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = YES;
        self.multipleTouchEnabled = YES;
        self.layer.cornerRadius = frame.size.width * 0.5;
        self.clipsToBounds = YES;
        self.layer.borderWidth = 1.25;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:blur];
        bv.frame = self.bounds;
        bv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        bv.userInteractionEnabled = NO;
        [self addSubview:bv];

        CGFloat w = frame.size.width, h = frame.size.height;
        NSString *syms[4] = { @"chevron.up", @"chevron.down", @"chevron.left", @"chevron.right" };
        CGRect rects[4] = {
            CGRectMake(w*0.5 - 14, 10, 28, 28),
            CGRectMake(w*0.5 - 14, h - 38, 28, 28),
            CGRectMake(10, h*0.5 - 14, 28, 28),
            CGRectMake(w - 38, h*0.5 - 14, 28, 28)
        };
        for (int i = 0; i != 4; i++) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:syms[i]]];
            iv.frame = rects[i];
            iv.tintColor = [UIColor colorWithWhite:1.0 alpha:0.88];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            [self addSubview:iv];
            _arrows[i] = iv;
        }
    }
    return self;
}

- (void)updateDirectionAtPoint:(CGPoint)p {
    CGFloat dx = p.x - self.bounds.size.width * 0.5;
    CGFloat dy = p.y - self.bounds.size.height * 0.5;
    uint32_t nextMask = 0;
    if (hypot(dx, dy) > 12.0) {
        if (fabs(dx) > fabs(dy)) nextMask = std::signbit(dx) ? KZ_PAD_LEFT : KZ_PAD_RIGHT;
        else nextMask = std::signbit(dy) ? KZ_PAD_UP : KZ_PAD_DOWN;
    }
    if (nextMask != _activeMask) {
        if (_activeMask) kz_ios_set_touch_button(_activeMask, 0);
        _activeMask = nextMask;
        if (_activeMask) {
            kz_ios_set_touch_button(_activeMask, 1);
            [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        }
        uint32_t masks[4] = { KZ_PAD_UP, KZ_PAD_DOWN, KZ_PAD_LEFT, KZ_PAD_RIGHT };
        for (int i = 0; i != 4; i++) {
            _arrows[i].tintColor = (_activeMask == masks[i]) ? [UIColor systemGreenColor] : [UIColor colorWithWhite:1.0 alpha:0.88];
        }
    }
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    UITouch *t = touches.anyObject;
    if (self.editMode) {
        _dragStartCenter = self.center;
        _dragStartTouch = [t locationInView:self.superview];
        return;
    }
    [self updateDirectionAtPoint:[t locationInView:self]];
}
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    UITouch *t = touches.anyObject;
    if (self.editMode) {
        CGPoint p = [t locationInView:self.superview];
        self.center = CGPointMake(_dragStartCenter.x + (p.x - _dragStartTouch.x),
                                  _dragStartCenter.y + (p.y - _dragStartTouch.y));
        return;
    }
    [self updateDirectionAtPoint:[t locationInView:self]];
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    if (self.editMode) {
        [[NSUserDefaults standardUserDefaults] setObject:NSStringFromCGPoint(self.center) forKey:@"kz_btn_pos_dpad"];
        return;
    }
    if (_activeMask) { kz_ios_set_touch_button(_activeMask, 0); _activeMask = 0; }
    for (int i = 0; i != 4; i++) _arrows[i].tintColor = [UIColor colorWithWhite:1.0 alpha:0.88];
}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }
- (void)handlePinch:(UIPinchGestureRecognizer *)gr {
    if (!self.editMode) return;
    if (gr.state == UIGestureRecognizerStateChanged || gr.state == UIGestureRecognizerStateEnded) {
        CGFloat cur = self.transform.a > 0.1 ? self.transform.a : 1.0;
        CGFloat next = fmin(1.8, fmax(0.6, cur * gr.scale));
        self.transform = CGAffineTransformMakeScale(next, next);
        gr.scale = 1.0;
        [[NSUserDefaults standardUserDefaults] setFloat:(float)next forKey:@"kz_btn_scale_dpad"];
    }
}
@end

@interface KZTouchOverlayView ()
@property (nonatomic, strong) UIView *controlsContainer;
@property (nonatomic, strong) UIVisualEffectView *topBar;
@property (nonatomic, strong) UIVisualEffectView *settingsPanel;
@property (nonatomic, assign) CGFloat hudOpacity;
@property (nonatomic, assign) CGFloat dragSensitivity;
@property (nonatomic, assign) BOOL editLayoutMode;
@property (nonatomic, assign) BOOL manualHidden;
@end

@implementation KZTouchOverlayView {
    UITouch *_leftStickTouch;
    CGPoint  _leftOrigin;
    UIVisualEffectView *_leftBase;
    UIVisualEffectView *_leftKnob;
    NSTimeInterval _forwardHoldStart;
    BOOL _sprintLocked;

    UITouch *_rightDragTouch;
    CGPoint  _lastRightPoint;
    NSTimer *_dragDecayTimer;
    BOOL     _layoutBuilt;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.multipleTouchEnabled = YES;
        self.backgroundColor = [UIColor clearColor];

        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        _hudOpacity = [ud objectForKey:@"kz_hud_opacity"] ? [ud floatForKey:@"kz_hud_opacity"] : 0.85f;
        _dragSensitivity = [ud objectForKey:@"kz_drag_sens"] ? [ud floatForKey:@"kz_drag_sens"] : 1.15f;

        _controlsContainer = [[UIView alloc] initWithFrame:self.bounds];
        _controlsContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _controlsContainer.alpha = _hudOpacity;
        _controlsContainer.userInteractionEnabled = YES;
        _controlsContainer.multipleTouchEnabled = YES;
        [self addSubview:_controlsContainer];

        UIBlurEffect *stickBlur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        _leftBase = [[UIVisualEffectView alloc] initWithEffect:stickBlur];
        _leftBase.frame = CGRectMake(0, 0, 116, 116);
        _leftBase.layer.cornerRadius = 58;
        _leftBase.clipsToBounds = YES;
        _leftBase.layer.borderWidth = 1.4;
        _leftBase.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
        _leftBase.hidden = YES;
        _leftBase.userInteractionEnabled = NO;
        [_controlsContainer addSubview:_leftBase];

        _leftKnob = [[UIVisualEffectView alloc] initWithEffect:stickBlur];
        _leftKnob.frame = CGRectMake(0, 0, 52, 52);
        _leftKnob.layer.cornerRadius = 26;
        _leftKnob.clipsToBounds = YES;
        _leftKnob.layer.borderWidth = 1.6;
        _leftKnob.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.6].CGColor;
        _leftKnob.hidden = YES;
        _leftKnob.userInteractionEnabled = NO;
        [_controlsContainer addSubview:_leftKnob];

        _dragDecayTimer = [NSTimer scheduledTimerWithTimeInterval:0.016 repeats:YES block:^(NSTimer * _Nonnull timer) {
            
        }];

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onControllerChanged)
                                                     name:GCControllerDidConnectNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onControllerChanged)
                                                     name:GCControllerDidDisconnectNotification object:nil];
    }
    return self;
}

- (void)onControllerChanged {
    BOOL hasHW = ([GCController controllers].count > 0);
    _controlsContainer.hidden = (hasHW || _manualHidden);
}

- (void)setupHUDIfNeeded {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (_layoutBuilt || w < 100) return;
    _layoutBuilt = YES;

    void (^addBtn)(NSString*, NSString*, NSString*, uint32_t, CGFloat, CGFloat, CGFloat, BOOL) =
    ^(NSString *bid, NSString *sym, NSString *fb, uint32_t mask, CGFloat x, CGFloat y, CGFloat sz, BOOL accent) {
        KZGlassButton *b = [[KZGlassButton alloc]
            initWithFrame:CGRectMake(x, y, sz, sz)
                    btnId:bid symbolName:sym fallback:fb mask:mask accent:accent];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSString *saved = [ud stringForKey:[NSString stringWithFormat:@"kz_btn_pos_%@", bid]];
        if (saved) b.center = CGPointFromString(saved);
        float sc = [ud floatForKey:[NSString stringWithFormat:@"kz_btn_scale_%@", bid]];
        if (sc > 0.1f) b.transform = CGAffineTransformMakeScale(sc, sc);
        [b addGestureRecognizer:[[UIPinchGestureRecognizer alloc] initWithTarget:b action:@selector(handlePinch:)]];
        [_controlsContainer addSubview:b];
    };

    /* Desna strana: FIRE (metak), AIM, face dugmad i GREN (eksplozija) */
    addBtn(@"fire",   nil,                      @"FIRE",  KZ_PAD_R1,       w - 115, h - 185, 70, YES);
    addBtn(@"aim",    @"scope",                 @"AIM",   KZ_PAD_R3,       w - 195, h - 195, 56, NO);
    addBtn(@"cross",  @"xmark",                 @"X",     KZ_PAD_CROSS,    w - 110, h - 95,  54, NO);
    addBtn(@"circle", @"circle",                @"O",     KZ_PAD_CIRCLE,   w - 180, h - 105, 50, NO);
    addBtn(@"square", @"square",                @"[]",    KZ_PAD_SQUARE,   w - 245, h - 125, 50, NO);
    addBtn(@"tri",    @"triangle",              @"/\\",   KZ_PAD_TRIANGLE, w - 245, h - 190, 50, NO);
    addBtn(@"gren",   @"burst.fill",            @"GREN",  KZ_PAD_L1,       w - 110, h - 265, 50, YES);

    /* Leva donja strana: Grupisani D-Pad krstic (sve 4 strelice se pomeraju zajedno) */
    KZDpadClusterView *dpad = [[KZDpadClusterView alloc] initWithFrame:CGRectMake(32, h - 166, 118, 118)];
    NSString *savedDpad = [[NSUserDefaults standardUserDefaults] stringForKey:@"kz_btn_pos_dpad"];
    if (savedDpad) dpad.center = CGPointFromString(savedDpad);
    float dsc = [[NSUserDefaults standardUserDefaults] floatForKey:@"kz_btn_scale_dpad"];
    if (dsc > 0.1f) dpad.transform = CGAffineTransformMakeScale(dsc, dsc);
    [dpad addGestureRecognizer:[[UIPinchGestureRecognizer alloc] initWithTarget:dpad action:@selector(handlePinch:)]];
    [_controlsContainer addSubview:dpad];
    addBtn(@"melee",  @"shield.lefthalf.filled",@"ALT",   KZ_PAD_L2,       32,      h - 228, 44, NO);
    addBtn(@"sprint", @"figure.run",            @"L3",    KZ_PAD_L3,       86,      h - 228, 44, NO);

    /* Gore: SELECT i START (PAUSE) pored centralnog HUD bara */
    addBtn(@"select", @"rectangle.on.rectangle",@"SEL",   KZ_PAD_SELECT,   w * 0.5 - 125, 14, 38, NO);
    addBtn(@"start",  @"pause.fill",            @"PAUSE", KZ_PAD_START,    w * 0.5 + 87,  14, 38, NO);

    [self buildTopGlassBar:w];
    [self buildSettingsPanel:w];
    [self onControllerChanged];
}

- (void)buildTopGlassBar:(CGFloat)w {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    _topBar = [[UIVisualEffectView alloc] initWithEffect:blur];
    _topBar.frame = CGRectMake(w * 0.5 - 76, 12, 152, 36);
    _topBar.layer.cornerRadius = 18;
    _topBar.clipsToBounds = YES;
    _topBar.layer.borderWidth = 1.0;
    _topBar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
    [self addSubview:_topBar];

    UIButton *gearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    gearBtn.frame = CGRectMake(8, 2, 76, 32);
    [gearBtn setTitle:@"HUD" forState:UIControlStateNormal];
    [gearBtn setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
    gearBtn.tintColor = [UIColor whiteColor];
    gearBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [gearBtn addTarget:self action:@selector(toggleSettingsPanel) forControlEvents:UIControlEventTouchUpInside];
    [_topBar.contentView addSubview:gearBtn];

    UIButton *eyeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    eyeBtn.frame = CGRectMake(88, 2, 56, 32);
    [eyeBtn setImage:[UIImage systemImageNamed:@"eye.slash.fill"] forState:UIControlStateNormal];
    eyeBtn.tintColor = [UIColor whiteColor];
    [eyeBtn addTarget:self action:@selector(toggleManualHide) forControlEvents:UIControlEventTouchUpInside];
    [_topBar.contentView addSubview:eyeBtn];
}

- (void)buildSettingsPanel:(CGFloat)w {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
    _settingsPanel = [[UIVisualEffectView alloc] initWithEffect:blur];
    _settingsPanel.frame = CGRectMake(w * 0.5 - 155, 56, 310, 215);
    _settingsPanel.layer.cornerRadius = 22;
    _settingsPanel.clipsToBounds = YES;
    _settingsPanel.layer.borderWidth = 1.2;
    _settingsPanel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
    _settingsPanel.hidden = YES;
    [self addSubview:_settingsPanel];

    UILabel *opLbl = [[UILabel alloc] initWithFrame:CGRectMake(18, 14, 274, 20)];
    opLbl.text = @"Liquid Glass Opacity";
    opLbl.textColor = [UIColor whiteColor];
    opLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [_settingsPanel.contentView addSubview:opLbl];

    UISlider *opSlider = [[UISlider alloc] initWithFrame:CGRectMake(18, 36, 274, 28)];
    opSlider.minimumValue = 0.15f; opSlider.maximumValue = 1.0f; opSlider.value = _hudOpacity;
    [opSlider addTarget:self action:@selector(onOpacityChanged:) forControlEvents:UIControlEventValueChanged];
    [_settingsPanel.contentView addSubview:opSlider];

    UILabel *sensLbl = [[UILabel alloc] initWithFrame:CGRectMake(18, 72, 274, 20)];
    sensLbl.text = @"1:1 Touch-Drag Aim Sensitivity";
    sensLbl.textColor = [UIColor whiteColor];
    sensLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [_settingsPanel.contentView addSubview:sensLbl];

    UISlider *sensSlider = [[UISlider alloc] initWithFrame:CGRectMake(18, 94, 274, 28)];
    sensSlider.minimumValue = 0.3f; sensSlider.maximumValue = 3.0f; sensSlider.value = _dragSensitivity;
    [sensSlider addTarget:self action:@selector(onSensitivityChanged:) forControlEvents:UIControlEventValueChanged];
    [_settingsPanel.contentView addSubview:sensSlider];

    UIButton *moveBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    moveBtn.frame = CGRectMake(18, 134, 132, 34);
    moveBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.15];
    moveBtn.layer.cornerRadius = 10;
    [moveBtn setTitle:@"Move & Pinch Size" forState:UIControlStateNormal];
    [moveBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    moveBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    [moveBtn addTarget:self action:@selector(toggleEditLayout:) forControlEvents:UIControlEventTouchUpInside];
    [_settingsPanel.contentView addSubview:moveBtn];

    UIButton *resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    resetBtn.frame = CGRectMake(160, 134, 132, 34);
    resetBtn.backgroundColor = [UIColor colorWithRed:1.0 green:0.35 blue:0.25 alpha:0.25];
    resetBtn.layer.cornerRadius = 10;
    [resetBtn setTitle:@"Reset Layout" forState:UIControlStateNormal];
    [resetBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    resetBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    [resetBtn addTarget:self action:@selector(resetButtonPositions) forControlEvents:UIControlEventTouchUpInside];
    [_settingsPanel.contentView addSubview:resetBtn];

    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    doneBtn.frame = CGRectMake(18, 174, 274, 30);
    [doneBtn setTitle:@"Close Menu" forState:UIControlStateNormal];
    [doneBtn setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [doneBtn addTarget:self action:@selector(toggleSettingsPanel) forControlEvents:UIControlEventTouchUpInside];
    [_settingsPanel.contentView addSubview:doneBtn];
}

- (void)toggleSettingsPanel { _settingsPanel.hidden = !_settingsPanel.hidden; }
- (void)toggleManualHide { _manualHidden = !_manualHidden; _controlsContainer.hidden = _manualHidden; }
- (void)onOpacityChanged:(UISlider *)s {
    _hudOpacity = s.value; _controlsContainer.alpha = _hudOpacity;
    [[NSUserDefaults standardUserDefaults] setFloat:_hudOpacity forKey:@"kz_hud_opacity"];
}
- (void)onSensitivityChanged:(UISlider *)s {
    _dragSensitivity = s.value;
    [[NSUserDefaults standardUserDefaults] setFloat:_dragSensitivity forKey:@"kz_drag_sens"];
}
- (void)toggleEditLayout:(UIButton *)sender {
    _editLayoutMode = !_editLayoutMode;
    [sender setTitle:(_editLayoutMode ? @"Done Editing" : @"Move & Pinch Size") forState:UIControlStateNormal];
    sender.backgroundColor = _editLayoutMode ? [UIColor colorWithRed:0.2 green:0.8 blue:0.4 alpha:0.35] : [UIColor colorWithWhite:1.0 alpha:0.15];
    for (UIView *sub in _controlsContainer.subviews) {
        if ([sub isKindOfClass:[KZGlassButton class]]) ((KZGlassButton *)sub).editMode = _editLayoutMode;
        if ([sub isKindOfClass:[KZDpadClusterView class]]) ((KZDpadClusterView *)sub).editMode = _editLayoutMode;
    }
}
- (void)resetButtonPositions {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    for (UIView *sub in [_controlsContainer.subviews copy]) {
        if ([sub isKindOfClass:[KZGlassButton class]]) {
            KZGlassButton *b = (KZGlassButton *)sub;
            [ud removeObjectForKey:[NSString stringWithFormat:@"kz_btn_pos_%@", b.btnId]];
            [ud removeObjectForKey:[NSString stringWithFormat:@"kz_btn_scale_%@", b.btnId]];
            [b removeFromSuperview];
        } else if ([sub isKindOfClass:[KZDpadClusterView class]]) {
            [ud removeObjectForKey:@"kz_btn_pos_dpad"];
            [ud removeObjectForKey:@"kz_btn_scale_dpad"];
            [sub removeFromSuperview];
        }
    }
    [_topBar removeFromSuperview];
    [_settingsPanel removeFromSuperview];
    _layoutBuilt = NO;
    [self setupHUDIfNeeded];
}

- (void)setSprintVisualActive:(BOOL)active {
    if (active) {
        _leftBase.layer.borderColor = [UIColor systemGreenColor].CGColor;
        _leftKnob.layer.borderColor = [UIColor systemGreenColor].CGColor;
        _leftBase.backgroundColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.40 alpha:0.25];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            _leftBase.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
            _leftKnob.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.60].CGColor;
            _leftBase.backgroundColor = [UIColor clearColor];
        });
    }
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.multipleTouchEnabled = YES;
    CGFloat midX = self.bounds.size.width * 0.42;
    for (UITouch *t in touches) {
        if ([t.view isKindOfClass:[KZGlassButton class]] || [t.view isDescendantOfView:_topBar] || [t.view isDescendantOfView:_settingsPanel]) continue;
        CGPoint p = [t locationInView:self];
        if (p.x < midX && !_leftStickTouch) {
            _leftStickTouch = t; _leftOrigin = p;
            _leftBase.center = p; _leftKnob.center = p;
            _leftBase.hidden = NO; _leftKnob.hidden = NO;
            _forwardHoldStart = 0;
        } else if (p.x >= midX && !_rightDragTouch) {
            _rightDragTouch = t; _lastRightPoint = p;
        }
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    const CGFloat maxR = 54.0;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    for (UITouch *t in touches) {
        CGPoint p = [t locationInView:self];
        if (t == _leftStickTouch) {
            CGFloat dx = p.x - _leftOrigin.x, dy = p.y - _leftOrigin.y, d = hypot(dx, dy);
            if (d > maxR) { dx = dx * maxR / d; dy = dy * maxR / d; }
            _leftKnob.center = CGPointMake(_leftOrigin.x + dx, _leftOrigin.y + dy);
            float nx = (float)(dx / maxR), ny = (float)(dy / maxR);
            kz_ios_set_touch_stick(0, nx, ny);
            if (ny < -0.78f) {
                if (_forwardHoldStart == 0) _forwardHoldStart = now;
                else if (!_sprintLocked && (now - _forwardHoldStart) >= 0.5) {
                    _sprintLocked = YES;
                    kz_ios_set_touch_button(KZ_PAD_L3, 1);
                    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
                    [self setSprintVisualActive:YES];
                }
            } else if (ny > 0.25f) {
                _forwardHoldStart = 0;
                if (_sprintLocked) { _sprintLocked = NO; kz_ios_set_touch_button(KZ_PAD_L3, 0); }
            }
        } else if (t == _rightDragTouch) {
            CGFloat dx = p.x - _lastRightPoint.x, dy = p.y - _lastRightPoint.y;
            _lastRightPoint = p;
            kz_ios_add_raw_aim((float)dx, (float)dy, (float)_dragSensitivity);
        }
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) {
        if (t == _leftStickTouch) {
            _leftStickTouch = nil; _leftBase.hidden = YES; _leftKnob.hidden = YES; _forwardHoldStart = 0;
            if (_sprintLocked) {
                kz_ios_set_touch_stick(0, 0.0f, -1.0f);
                kz_ios_set_touch_button(KZ_PAD_L3, 1);
            } else {
                kz_ios_set_touch_stick(0, 0.0f, 0.0f);
            }
        } else if (t == _rightDragTouch) {
            _rightDragTouch = nil;
        }
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }
@end

@implementation KZMetalViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.multipleTouchEnabled = YES;
    self.view.backgroundColor = [UIColor blackColor];
    _metalHostView = [[KZMetalHostView alloc] initWithFrame:self.view.bounds];
    _metalHostView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _metalHostView.contentScaleFactor = MIN([UIScreen mainScreen].nativeScale, 2.0);
    [self.view addSubview:_metalHostView];

    _touchOverlay = [[KZTouchOverlayView alloc] initWithFrame:self.view.bounds];
    _touchOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_touchOverlay];

    CGFloat scale = MIN([UIScreen mainScreen].nativeScale, 2.0);
    uint32_t rawW = (uint32_t)(self.view.bounds.size.width * scale);
    uint32_t rawH = (uint32_t)(self.view.bounds.size.height * scale);
    uint32_t pxW = rawW > rawH ? rawW : rawH;
    uint32_t pxH = rawW > rawH ? rawH : rawW;
    _metalHostView.metalLayer.drawableSize = CGSizeMake(pxW, pxH);
    kz_ios_register_metal_layer((__bridge void *)_metalHostView.metalLayer, pxW, pxH);
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_touchOverlay setupHUDIfNeeded];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat scale = MIN([UIScreen mainScreen].nativeScale, 2.0);
    uint32_t rawW = (uint32_t)(self.view.bounds.size.width * scale);
    uint32_t rawH = (uint32_t)(self.view.bounds.size.height * scale);
    uint32_t pxW = rawW > rawH ? rawW : rawH;
    uint32_t pxH = rawW > rawH ? rawH : rawW;
    uint32_t cfgW = 0, cfgH = 0;
    kz_ios_get_display_cfg(&cfgW, &cfgH, NULL, NULL, NULL);
    if (cfgW > 0 && cfgH > 0) { pxW = cfgW; pxH = cfgH; }
    _metalHostView.metalLayer.drawableSize = CGSizeMake(pxW, pxH);
    kz_ios_update_drawable_size(pxW, pxH);
}
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (void)showMissingFilesAlert:(NSString *)docsPath {
    NSString *msg = [NSString stringWithFormat:@"Copy PS3_GAME/USRDIR/EBOOT.elf and data_ps3.psarc into:\n%@", docsPath];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Game Files Required" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end
