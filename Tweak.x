#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const kAccentColorHexKey = @"CustomTikTokAccentHex";
static UIColor *cachedAccentColor = nil;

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

static BOOL IsTikTokBrandPink(UIColor *color) {
    if (!color) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return NO;
    if (a < 0.45) return NO;

    return (r >= 0.85 && r <= 1.0) &&
           (g >= 0.05 && g <= 0.30) &&
           (b >= 0.22 && b <= 0.46);
}

static void RefreshViewHierarchy(UIView *view) {
    if (!view) return;
    if (IsTikTokBrandPink(view.backgroundColor)) {
        view.backgroundColor = [GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(view.backgroundColor.CGColor)];
    }
    if (IsTikTokBrandPink(view.tintColor)) {
        view.tintColor = [GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(view.tintColor.CGColor)];
    }
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (IsTikTokBrandPink(lbl.textColor)) {
            lbl.textColor = GetCustomAccentColor();
        }
    }
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)view;
        UIColor *titleColor = [btn titleColorForState:UIControlStateNormal];
        if (IsTikTokBrandPink(titleColor)) {
            [btn setTitleColor:GetCustomAccentColor() forState:UIControlStateNormal];
        }
    }
    for (UIView *subview in view.subviews) {
        RefreshViewHierarchy(subview);
    }
}

@interface AccentColorController : NSObject <UIColorPickerViewControllerDelegate, UIGestureRecognizerDelegate>
+ (instancetype)sharedInstance;
- (void)attachGestureToWindow:(UIWindow *)window;
- (void)handleTwoFingerLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)presentColorPicker;
@end

@implementation AccentColorController

+ (instancetype)sharedInstance {
    static AccentColorController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AccentColorController alloc] init];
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

- (void)attachGestureToWindow:(UIWindow *)window {
    if (!window) return;
    for (UIGestureRecognizer *gr in window.gestureRecognizers) {
        if ([gr.name isEqualToString:@"TikTokAccentTwoFingerHold"]) return;
    }

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self
                action:@selector(handleTwoFingerLongPress:)];
    longPress.name = @"TikTokAccentTwoFingerHold";
    longPress.numberOfTouchesRequired = 2;
    longPress.minimumPressDuration = 5.0;
    longPress.cancelsTouchesInView = NO;
    longPress.delegate = self;
    [window addGestureRecognizer:longPress];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (void)handleTwoFingerLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [haptic impactOccurred];
        [self presentColorPicker];
    }
}

- (void)presentColorPicker {
    if (@available(iOS 14.0, *)) {
        UIWindow *keyWindow = [self getActiveWindow];
        UIViewController *rootVC = keyWindow.rootViewController;
        while (rootVC.presentedViewController) {
            rootVC = rootVC.presentedViewController;
        }
        if (!rootVC || [rootVC isKindOfClass:[UIColorPickerViewController class]]) return;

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

    UIWindow *keyWindow = [self getActiveWindow];
    RefreshViewHierarchy(keyWindow);
}

@end

%hook UIColor

+ (UIColor *)colorWithRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (alpha >= 0.45 && (red >= 0.85 && red <= 1.0) && (green >= 0.05 && green <= 0.30) && (blue >= 0.22 && blue <= 0.46)) {
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return %orig;
}

+ (UIColor *)colorWithDisplayP3Red:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (alpha >= 0.45 && (red >= 0.85 && red <= 1.0) && (green >= 0.05 && green <= 0.30) && (blue >= 0.22 && blue <= 0.46)) {
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return %orig;
}

%end

%hook UIView

- (void)setBackgroundColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        %orig([GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]);
        return;
    }
    %orig;
}

- (void)setTintColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        %orig([GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]);
        return;
    }
    %orig;
}

%end

%hook UILabel

- (void)setTextColor:(UIColor *)color {
    if (IsTikTokBrandPink(color)) {
        %orig([GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]);
        return;
    }
    %orig;
}

%end

%hook UIWindow

- (void)makeKeyAndVisible {
    %orig;
    [[AccentColorController sharedInstance] attachGestureToWindow:self];
}

%end

%ctor {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = [[AccentColorController sharedInstance] getActiveWindow];
        [[AccentColorController sharedInstance] attachGestureToWindow:win];
    });
}
