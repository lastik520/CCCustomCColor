#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSString *const kAccentColorHexKey = @"CustomTikTokAccentHex";
static NSString *const kRGBModeKey = @"CustomTikTokRGBMode";
static UIColor *cachedAccentColor = nil;
static BOOL isRGBModeEnabled = NO;
static CGFloat rgbHue = 0.0;
static NSTimer *rgbTimer = nil;

static UIColor *ColorFromHex(NSString *hexString) {
    if (!hexString || hexString.length == 0) return nil;
    unsigned rgbValue = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hexString];
    if ([hexString hasPrefix:@"#"]) {
        [scanner setScanLocation:1];
    }
    [scanner scanHexInt:&rgbValue];
    return [UIColor colorWithRed:((rgbValue & 0xFF0000) >> 16)/255.0
                           green:((rgbValue & 0xFF00) >> 8)/255.0
                            blue:(rgbValue & 0xFF)/255.0
                           alpha:1.0];
}

static NSString *HexFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return @"#8A2BE2";
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            lroundf(r * 255), lroundf(g * 255), lroundf(b * 255)];
}

static UIColor *GetCustomAccentColor(void) {
    if (isRGBModeEnabled) {
        return [UIColor colorWithHue:rgbHue saturation:0.88 brightness:1.0 alpha:1.0];
    }
    if (!cachedAccentColor) {
        NSString *savedHex = [[NSUserDefaults standardUserDefaults] stringForKey:kAccentColorHexKey];
        if (!savedHex) {
            savedHex = @"#8A2BE2";
            [[NSUserDefaults standardUserDefaults] setObject:savedHex forKey:kAccentColorHexKey];
        }
        cachedAccentColor = ColorFromHex(savedHex);
    }
    return cachedAccentColor;
}

static BOOL IsTikTokBrandPinkRGBA(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (a < 0.30) return NO;
    BOOL isRedDominant = (r >= 0.72 && r <= 1.0);
    BOOL isGreenLow = (g >= 0.0 && g <= 0.42);
    BOOL isBluePinkish = (b >= 0.08 && b <= 0.56);
    BOOL isPinkRatio = (r - g >= 0.42);
    return isRedDominant && isGreenLow && isBluePinkish && isPinkRatio;
}

static BOOL IsTikTokBrandCGColor(CGColorRef cg) {
    if (!cg) return NO;
    size_t count = CGColorGetNumberOfComponents(cg);
    const CGFloat *comps = CGColorGetComponents(cg);
    if (!comps || count < 3) return NO;
    CGFloat r = comps[0];
    CGFloat g = comps[1];
    CGFloat b = comps[2];
    CGFloat a = (count >= 4) ? comps[3] : 1.0;
    return IsTikTokBrandPinkRGBA(r, g, b, a);
}

static BOOL IsTikTokBrandPink(UIColor *color) {
    if (!color) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        return IsTikTokBrandPinkRGBA(r, g, b, a);
    }
    return IsTikTokBrandCGColor(color.CGColor);
}

// Перекрашивание растрового UIImage (иконки лайка сбоку), если в нём преобладает фирменный красный TikTok
static UIImage *RecolorHeartImageIfNeeded(UIImage *image) {
    if (!image || image.size.width <= 0 || image.size.height <= 0) return image;
    // Обрабатываем только небольшие UI-иконки (лайки, значки), не трогая видео/аватарки
    if (image.size.width > 90 || image.size.height > 90) return image;

    CGImageRef cgImg = image.CGImage;
    if (!cgImg) return image;

    size_t width = CGImageGetWidth(cgImg);
    size_t height = CGImageGetHeight(cgImg);
    if (width == 0 || height == 0 || width > 280 || height > 280) return image;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    unsigned char *rawData = (unsigned char *)calloc(height * width * 4, sizeof(unsigned char));
    if (!rawData) {
        CGColorSpaceRelease(colorSpace);
        return image;
    }

    CGContextRef context = CGBitmapContextCreate(rawData, width, height, 8, width * 4, colorSpace,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!context) {
        free(rawData);
        return image;
    }

    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImg);
    CGContextRelease(context);

    NSUInteger brandPixels = 0;
    NSUInteger visiblePixels = 0;
    size_t totalPixels = width * height;

    for (size_t i = 0; i < totalPixels; i++) {
        size_t idx = i * 4;
        CGFloat a = rawData[idx + 3] / 255.0;
        if (a > 0.25) {
            visiblePixels++;
            CGFloat r = (rawData[idx] / 255.0) / a;
            CGFloat g = (rawData[idx + 1] / 255.0) / a;
            CGFloat b = (rawData[idx + 2] / 255.0) / a;
            if (IsTikTokBrandPinkRGBA(r, g, b, a)) {
                brandPixels++;
            }
        }
    }
    free(rawData);

    // Если минимум 20% видимых пикселей иконки — фирменный красный лайк TikTok, перекрашиваем через шаблон
    if (visiblePixels > 0 && ((double)brandPixels / (double)visiblePixels) >= 0.20) {
        UIColor *targetColor = GetCustomAccentColor();
        UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
        CGRect rect = CGRectMake(0, 0, image.size.width, image.size.height);
        [targetColor setFill];
        UIRectFill(rect);
        [image drawInRect:rect blendMode:kCGBlendModeDestinationIn alpha:1.0];
        UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return tinted ?: image;
    }

    return image;
}

static void RefreshLayerHierarchy(CALayer *layer) {
    if (!layer) return;
    if (IsTikTokBrandCGColor(layer.backgroundColor)) {
        CGFloat a = CGColorGetAlpha(layer.backgroundColor);
        layer.backgroundColor = [GetCustomAccentColor() colorWithAlphaComponent:a].CGColor;
    }
    if (IsTikTokBrandCGColor(layer.borderColor)) {
        CGFloat a = CGColorGetAlpha(layer.borderColor);
        layer.borderColor = [GetCustomAccentColor() colorWithAlphaComponent:a].CGColor;
    }
    if ([layer isKindOfClass:[CAShapeLayer class]]) {
        CAShapeLayer *shape = (CAShapeLayer *)layer;
        if (IsTikTokBrandCGColor(shape.fillColor)) {
            CGFloat a = CGColorGetAlpha(shape.fillColor);
            shape.fillColor = [GetCustomAccentColor() colorWithAlphaComponent:a].CGColor;
        }
        if (IsTikTokBrandCGColor(shape.strokeColor)) {
            CGFloat a = CGColorGetAlpha(shape.strokeColor);
            shape.strokeColor = [GetCustomAccentColor() colorWithAlphaComponent:a].CGColor;
        }
    }
    NSArray *sublayers = [layer.sublayers copy];
    for (CALayer *sublayer in sublayers) {
        RefreshLayerHierarchy(sublayer);
    }
}

static void RefreshViewHierarchy(UIView *view) {
    if (!view) return;
    if (IsTikTokBrandPink(view.backgroundColor)) {
        CGFloat a = CGColorGetAlpha(view.backgroundColor.CGColor);
        view.backgroundColor = [GetCustomAccentColor() colorWithAlphaComponent:a];
    }
    if (IsTikTokBrandPink(view.tintColor)) {
        CGFloat a = CGColorGetAlpha(view.tintColor.CGColor);
        view.tintColor = [GetCustomAccentColor() colorWithAlphaComponent:a];
    }
    if ([view isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)view;
        if (iv.image) {
            UIImage *recolored = RecolorHeartImageIfNeeded(iv.image);
            if (recolored != iv.image) {
                iv.image = recolored;
            }
        }
    }
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (IsTikTokBrandPink(lbl.textColor)) {
            lbl.textColor = GetCustomAccentColor();
        }
    }
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)view;
        UIControlState states[] = {UIControlStateNormal, UIControlStateHighlighted, UIControlStateSelected, UIControlStateDisabled};
        for (int i = 0; i < 4; i++) {
            UIColor *titleColor = [btn titleColorForState:states[i]];
            if (IsTikTokBrandPink(titleColor)) {
                [btn setTitleColor:GetCustomAccentColor() forState:states[i]];
            }
            UIImage *btnImg = [btn imageForState:states[i]];
            if (btnImg) {
                UIImage *recoloredBtnImg = RecolorHeartImageIfNeeded(btnImg);
                if (recoloredBtnImg != btnImg) {
                    [btn setImage:recoloredBtnImg forState:states[i]];
                }
            }
        }
    }
    if ([view isKindOfClass:[UIProgressView class]]) {
        UIProgressView *pv = (UIProgressView *)view;
        if (IsTikTokBrandPink(pv.progressTintColor)) {
            pv.progressTintColor = GetCustomAccentColor();
        }
    }
    if ([view isKindOfClass:[UISwitch class]]) {
        UISwitch *sw = (UISwitch *)view;
        if (IsTikTokBrandPink(sw.onTintColor)) {
            sw.onTintColor = GetCustomAccentColor();
        }
    }
    RefreshLayerHierarchy(view.layer);
    NSArray *subviews = [view.subviews copy];
    for (UIView *subview in subviews) {
        RefreshViewHierarchy(subview);
    }
}

@interface AccentColorController : NSObject <UIColorPickerViewControllerDelegate, UIGestureRecognizerDelegate>
+ (instancetype)sharedInstance;
- (UIWindow *)getActiveWindow;
- (void)attachGestureToWindow:(UIWindow *)window;
- (void)showActionMenu;
- (void)presentColorPicker;
- (void)toggleRGBMode;
- (void)refreshAllWindows;
@end

@implementation AccentColorController

+ (instancetype)sharedInstance {
    static AccentColorController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AccentColorController alloc] init];
        isRGBModeEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:kRGBModeKey];
        if (isRGBModeEnabled) {
            [instance startRGBTimer];
        }
    });
    return instance;
}

- (UIWindow *)getActiveWindow {
    UIWindow *fallbackWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            for (UIWindow *w in windowScene.windows) {
                if (w.isKeyWindow) return w;
                if (!fallbackWindow) fallbackWindow = w;
            }
        }
    }
    return fallbackWindow;
}

- (void)refreshAllWindows {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            for (UIWindow *w in windowScene.windows) {
                RefreshViewHierarchy(w);
            }
        }
    }
}

- (void)startRGBTimer {
    [rgbTimer invalidate];
    rgbTimer = [NSTimer scheduledTimerWithTimeInterval:0.12 repeats:YES block:^(NSTimer * _Nonnull timer) {
        if (!isRGBModeEnabled) {
            [timer invalidate];
            return;
        }
        rgbHue += 0.015;
        if (rgbHue > 1.0) rgbHue -= 1.0;
        [self refreshAllWindows];
    }];
}

- (void)toggleRGBMode {
    isRGBModeEnabled = !isRGBModeEnabled;
    [[NSUserDefaults standardUserDefaults] setBool:isRGBModeEnabled forKey:kRGBModeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    if (isRGBModeEnabled) {
        [self startRGBTimer];
    } else {
        [rgbTimer invalidate];
        rgbTimer = nil;
        [self refreshAllWindows];
    }
}

- (void)attachGestureToWindow:(UIWindow *)window {
    if (!window) return;
    for (UIGestureRecognizer *gr in window.gestureRecognizers) {
        if ([gr.name isEqualToString:@"TikTokAccentTwoFingerFiveTaps"]) return;
    }

    UITapGestureRecognizer *fiveTapTwoFingers = [[UITapGestureRecognizer alloc]
        initWithTarget:self
                action:@selector(handleTwoFingerFiveTaps:)];
    fiveTapTwoFingers.name = @"TikTokAccentTwoFingerFiveTaps";
    fiveTapTwoFingers.numberOfTouchesRequired = 2;
    fiveTapTwoFingers.numberOfTapsRequired = 5;
    fiveTapTwoFingers.cancelsTouchesInView = NO;
    fiveTapTwoFingers.delaysTouchesBegan = NO;
    fiveTapTwoFingers.delaysTouchesEnded = NO;
    fiveTapTwoFingers.delegate = self;
    [window addGestureRecognizer:fiveTapTwoFingers];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    return YES;
}

- (void)handleTwoFingerFiveTaps:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateRecognized) {
        [self showActionMenu];
    }
}

- (UIViewController *)topMostController {
    UIWindow *keyWindow = [self getActiveWindow];
    UIViewController *rootVC = keyWindow.rootViewController;
    while (rootVC.presentedViewController) {
        rootVC = rootVC.presentedViewController;
    }
    return rootVC;
}

- (void)showActionMenu {
    UIViewController *rootVC = [self topMostController];
    if (!rootVC || [rootVC isKindOfClass:[UIAlertController class]] || [rootVC isKindOfClass:[UIColorPickerViewController class]]) return;

    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
    [haptic impactOccurred];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"CCCustomCColor"
                                                                   message:@"Настройка акцентного цвета TikTok"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:@"🎨 Выбрать свой цвет (Палитра)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        if (isRGBModeEnabled) {
            isRGBModeEnabled = NO;
            [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kRGBModeKey];
            [rgbTimer invalidate];
        }
        [self presentColorPicker];
    }]];

    NSString *rgbTitle = isRGBModeEnabled ? @"🌈 RGB-перелив: ВКЛ (Выключить)" : @"🌈 RGB-перелив (Радужный режим)";
    [sheet addAction:[UIAlertAction actionWithTitle:rgbTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self toggleRGBMode];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"⚡ Неоновый голубой (#00F2EA)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        isRGBModeEnabled = NO;
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kRGBModeKey];
        cachedAccentColor = ColorFromHex(@"#00F2EA");
        [[NSUserDefaults standardUserDefaults] setObject:@"#00F2EA" forKey:kAccentColorHexKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self refreshAllWindows];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"🔄 Сбросить на сток (#FE2C55)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        isRGBModeEnabled = NO;
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kRGBModeKey];
        cachedAccentColor = ColorFromHex(@"#FE2C55");
        [[NSUserDefaults standardUserDefaults] setObject:@"#FE2C55" forKey:kAccentColorHexKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self refreshAllWindows];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];

    [rootVC presentViewController:sheet animated:YES completion:nil];
}

- (void)presentColorPicker {
    if (@available(iOS 14.0, *)) {
        UIViewController *rootVC = [self topMostController];
        if (!rootVC) return;

        UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
        picker.selectedColor = GetCustomAccentColor();
        picker.supportsAlpha = NO;
        picker.delegate = self;
        [rootVC presentViewController:picker animated:YES completion:nil];
    }
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController API_AVAILABLE(ios(14.0)) {
    UIColor *newColor = viewController.selectedColor;
    cachedAccentColor = newColor;

    NSString *hex = HexFromColor(newColor);
    [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kAccentColorHexKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    [self refreshAllWindows];
}

@end

static void SwizzleInstanceMethod(Class cls, SEL origSel, SEL swizSel) {
    Method origMethod = class_getInstanceMethod(cls, origSel);
    Method swizMethod = class_getInstanceMethod(cls, swizSel);
    if (origMethod && swizMethod) {
        method_exchangeImplementations(origMethod, swizMethod);
    }
}

static void SwizzleClassMethod(Class cls, SEL origSel, SEL swizSel) {
    Method origMethod = class_getClassMethod(cls, origSel);
    Method swizMethod = class_getClassMethod(cls, swizSel);
    if (origMethod && swizMethod) {
        method_exchangeImplementations(origMethod, swizMethod);
    }
}

@implementation UIColor (CustomAccent)
+ (UIColor *)cc_colorWithRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (IsTikTokBrandPinkRGBA(red, green, blue, alpha)) {
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return [self cc_colorWithRed:red green:green blue:blue alpha:alpha];
}

+ (UIColor *)cc_colorWithDisplayP3Red:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (IsTikTokBrandPinkRGBA(red, green, blue, alpha)) {
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return [self cc_colorWithDisplayP3Red:red green:green blue:blue alpha:alpha];
}

+ (UIColor *)cc_colorNamed:(NSString *)name {
    UIColor *orig = [self cc_colorNamed:name];
    if (IsTikTokBrandPink(orig)) {
        return GetCustomAccentColor();
    }
    return orig;
}
@end

@implementation UIImageView (CustomAccent)
- (void)cc_setImage:(UIImage *)image {
    UIImage *processed = RecolorHeartImageIfNeeded(image);
    [self cc_setImage:processed];
}
@end

@implementation CAShapeLayer (CustomAccent)
- (void)cc_setFillColor:(CGColorRef)color {
    if (IsTikTokBrandCGColor(color)) {
        CGFloat a = CGColorGetAlpha(color);
        [self cc_setFillColor:[GetCustomAccentColor() colorWithAlphaComponent:a].CGColor];
        return;
    }
    [self cc_setFillColor:color];
}

- (void)cc_setStrokeColor:(CGColorRef)color {
    if (IsTikTokBrandCGColor(color)) {
        CGFloat a = CGColorGetAlpha(color);
        [self cc_setStrokeColor:[GetCustomAccentColor() colorWithAlphaComponent:a].CGColor];
        return;
    }
    [self cc_setStrokeColor:color];
}
@end

@implementation UIView (CustomAccent)
- (void)cc_setBackgroundColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        [self cc_setBackgroundColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setBackgroundColor:color];
}

- (void)cc_setTintColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        [self cc_setTintColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTintColor:color];
}

- (void)cc_didMoveToWindow {
    [self cc_didMoveToWindow];
    if (self.window) {
        if (IsTikTokBrandPink(self.backgroundColor)) {
            self.backgroundColor = [GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(self.backgroundColor.CGColor)];
        }
        if (IsTikTokBrandPink(self.tintColor)) {
            self.tintColor = [GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(self.tintColor.CGColor)];
        }
    }
}
@end

@implementation UILabel (CustomAccent)
- (void)cc_setTextColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        [self cc_setTextColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTextColor:color];
}
@end

@implementation UIButton (CustomAccent)
- (void)cc_setTitleColor:(UIColor *)color forState:(UIControlState)state {
    if (IsTikTokBrandPink(color)) {
        [self cc_setTitleColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)] forState:state];
        return;
    }
    [self cc_setTitleColor:color forState:state];
}

- (void)cc_setImage:(UIImage *)image forState:(UIControlState)state {
    UIImage *processed = RecolorHeartImageIfNeeded(image);
    [self cc_setImage:processed forState:state];
}
@end

@implementation UIProgressView (CustomAccent)
- (void)cc_setProgressTintColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        [self cc_setProgressTintColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setProgressTintColor:color];
}
@end

@implementation UISwitch (CustomAccent)
- (void)cc_setOnTintColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        [self cc_setOnTintColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setOnTintColor:color];
}
@end

@implementation UIWindow (CustomAccent)
- (void)cc_makeKeyAndVisible {
    [self cc_makeKeyAndVisible];
    [[AccentColorController sharedInstance] attachGestureToWindow:self];
}
@end

__attribute__((constructor))
static void InitCustomAccentTweak(void) {
    SwizzleClassMethod([UIColor class], @selector(colorWithRed:green:blue:alpha:), @selector(cc_colorWithRed:green:blue:alpha:));
    SwizzleClassMethod([UIColor class], @selector(colorWithDisplayP3Red:green:blue:alpha:), @selector(cc_colorWithDisplayP3Red:green:blue:alpha:));
    SwizzleClassMethod([UIColor class], @selector(colorNamed:), @selector(cc_colorNamed:));

    SwizzleInstanceMethod([UIImageView class], @selector(setImage:), @selector(cc_setImage:));
    SwizzleInstanceMethod([CAShapeLayer class], @selector(setFillColor:), @selector(cc_setFillColor:));
    SwizzleInstanceMethod([CAShapeLayer class], @selector(setStrokeColor:), @selector(cc_setStrokeColor:));

    SwizzleInstanceMethod([UIView class], @selector(setBackgroundColor:), @selector(cc_setBackgroundColor:));
    SwizzleInstanceMethod([UIView class], @selector(setTintColor:), @selector(cc_setTintColor:));
    SwizzleInstanceMethod([UIView class], @selector(didMoveToWindow), @selector(cc_didMoveToWindow));
    SwizzleInstanceMethod([UILabel class], @selector(setTextColor:), @selector(cc_setTextColor:));
    SwizzleInstanceMethod([UIButton class], @selector(setTitleColor:forState:), @selector(cc_setTitleColor:forState:));
    SwizzleInstanceMethod([UIButton class], @selector(setImage:forState:), @selector(cc_setImage:forState:));
    SwizzleInstanceMethod([UIProgressView class], @selector(setProgressTintColor:), @selector(cc_setProgressTintColor:));
    SwizzleInstanceMethod([UISwitch class], @selector(setOnTintColor:), @selector(cc_setOnTintColor:));
    SwizzleInstanceMethod([UIWindow class], @selector(makeKeyAndVisible), @selector(cc_makeKeyAndVisible));

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = [[AccentColorController sharedInstance] getActiveWindow];
        [[AccentColorController sharedInstance] attachGestureToWindow:win];
        [[AccentColorController sharedInstance] refreshAllWindows];
    });
}
