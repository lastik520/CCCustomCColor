#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSString *const kAccentColorHexKey = @"CustomTikTokAccentHex";
static UIColor *cachedAccentColor = nil;

// Конвертация HEX в UIColor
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

// Конвертация UIColor в HEX
static NSString *HexFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return @"#8A2BE2";
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            lroundf(r * 255), lroundf(g * 255), lroundf(b * 255)];
}

// Получение текущего выбранного цвета (по умолчанию фиолетовый #8A2BE2)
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

// Проверка CGColor на принадлежность к розово-красному бренду TikTok (#FE2C55, #FF2C55, #EA284E и т.д.)
static BOOL IsTikTokBrandPinkCG(CGColorRef cgColor) {
    if (!cgColor) return NO;
    size_t numComponents = CGColorGetNumberOfComponents(cgColor);
    const CGFloat *components = CGColorGetComponents(cgColor);
    
    CGFloat r = 0, g = 0, b = 0, a = 1.0;
    if (numComponents == 4) {
        r = components[0];
        g = components[1];
        b = components[2];
        a = components[3];
    } else if (numComponents == 2) {
        // Grayscale (не наш розовый цвет)
        return NO;
    } else {
        UIColor *uiColor = [UIColor colorWithCGColor:cgColor];
        if (![uiColor getRed:&r green:&g blue:&b alpha:&a]) return NO;
    }

    if (a < 0.25) return NO;

    // Широкий охват всех фирменных розово-красных оттенков TikTok (включая состояния нажатия и затемнения)
    // Обычно в TikTok это R: 0.78..1.0, G: 0.05..0.32, B: 0.20..0.48
    BOOL isBrandPink = (r >= 0.78 && r <= 1.0) &&
                       (g >= 0.05 && g <= 0.32) &&
                       (b >= 0.20 && b <= 0.48) &&
                       (r > g * 2.2) &&
                       (r > b * 1.6);
    return isBrandPink;
}

static BOOL IsTikTokBrandPink(UIColor *color) {
    if (!color) return NO;
    return IsTikTokBrandPinkCG(color.CGColor);
}

static UIColor *ReplaceIfBrandPink(UIColor *color) {
    if (!color) return nil;
    if (IsTikTokBrandPink(color)) {
        CGFloat alpha = CGColorGetAlpha(color.CGColor);
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return color;
}

static CGColorRef ReplaceIfBrandPinkCG(CGColorRef cgColor) {
    if (!cgColor) return nil;
    if (IsTikTokBrandPinkCG(cgColor)) {
        CGFloat alpha = CGColorGetAlpha(cgColor);
        return [[GetCustomAccentColor() colorWithAlphaComponent:alpha] CGColor];
    }
    return cgColor;
}

// Рекурсивное обновление уже отрисованных элементов на экране
static void RefreshViewTreeColors(UIView *view) {
    if (!view) return;
    
    if (IsTikTokBrandPink(view.backgroundColor)) {
        view.backgroundColor = ReplaceIfBrandPink(view.backgroundColor);
    }
    if (IsTikTokBrandPink(view.tintColor)) {
        view.tintColor = ReplaceIfBrandPink(view.tintColor);
    }
    if (IsTikTokBrandPinkCG(view.layer.backgroundColor)) {
        view.layer.backgroundColor = ReplaceIfBrandPinkCG(view.layer.backgroundColor);
    }
    if (IsTikTokBrandPinkCG(view.layer.borderColor)) {
        view.layer.borderColor = ReplaceIfBrandPinkCG(view.layer.borderColor);
    }
    
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (IsTikTokBrandPink(lbl.textColor)) {
            lbl.textColor = ReplaceIfBrandPink(lbl.textColor);
        }
    } else if ([view isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)view;
        UIColor *normalColor = [btn titleColorForState:UIControlStateNormal];
        if (IsTikTokBrandPink(normalColor)) {
            [btn setTitleColor:ReplaceIfBrandPink(normalColor) forState:UIControlStateNormal];
        }
        UIColor *hlColor = [btn titleColorForState:UIControlStateHighlighted];
        if (IsTikTokBrandPink(hlColor)) {
            [btn setTitleColor:ReplaceIfBrandPink(hlColor) forState:UIControlStateHighlighted];
        }
        UIColor *selColor = [btn titleColorForState:UIControlStateSelected];
        if (IsTikTokBrandPink(selColor)) {
            [btn setTitleColor:ReplaceIfBrandPink(selColor) forState:UIControlStateSelected];
        }
    } else if ([view isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)view;
        if (iv.image && IsTikTokBrandPink(iv.tintColor)) {
            iv.image = [iv.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            iv.tintColor = ReplaceIfBrandPink(iv.tintColor);
        }
    } else if ([view isKindOfClass:[UISwitch class]]) {
        UISwitch *sw = (UISwitch *)view;
        if (IsTikTokBrandPink(sw.onTintColor)) {
            sw.onTintColor = ReplaceIfBrandPink(sw.onTintColor);
        }
    } else if ([view isKindOfClass:[UIProgressView class]]) {
        UIProgressView *pv = (UIProgressView *)view;
        if (IsTikTokBrandPink(pv.progressTintColor)) {
            pv.progressTintColor = ReplaceIfBrandPink(pv.progressTintColor);
        }
    }

    for (UIView *subview in view.subviews) {
        RefreshViewTreeColors(subview);
    }
}

// Контроллер палитры цветов iOS
@interface AccentColorPickerDelegate : NSObject <UIColorPickerViewControllerDelegate>
+ (instancetype)sharedInstance;
- (void)presentColorPicker;
@end

@implementation AccentColorPickerDelegate

+ (instancetype)sharedInstance {
    static AccentColorPickerDelegate *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AccentColorPickerDelegate alloc] init];
    });
    return instance;
}

- (void)presentColorPicker {
    if (@available(iOS 14.0, *)) {
        UIWindow *keyWindow = nil;
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive) {
                for (UIWindow *w in scene.windows) {
                    if (w.isKeyWindow) {
                        keyWindow = w;
                        break;
                    }
                }
            }
        }
        UIViewController *rootVC = keyWindow.rootViewController;
        while (rootVC.presentedViewController) {
            rootVC = rootVC.presentedViewController;
        }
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

    // Обновляем цвета во всех открытых окнах
    for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
        for (UIWindow *w in scene.windows) {
            RefreshViewTreeColors(w);
        }
    }
}

@end

// 1. Глобальный перехват создания цветов (покрывает 90% кастомных движков отрисовки TikTok)
%hook UIColor

+ (UIColor *)colorWithRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    UIColor *origColor = %orig;
    return ReplaceIfBrandPink(origColor);
}

+ (UIColor *)colorWithDisplayP3Red:(CGFloat)displayP3Red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    UIColor *origColor = %orig;
    return ReplaceIfBrandPink(origColor);
}

%end

// 2. Перехват низкоуровневых слоев CALayer (кнопки, скругленные плашки, прогресс-бары, бордеры)
%hook CALayer

- (void)setBackgroundColor:(CGColorRef)backgroundColor {
    %orig(ReplaceIfBrandPinkCG(backgroundColor));
}

- (void)setBorderColor:(CGColorRef)borderColor {
    %orig(ReplaceIfBrandPinkCG(borderColor));
}

%end

%hook CAShapeLayer

- (void)setFillColor:(CGColorRef)fillColor {
    %orig(ReplaceIfBrandPinkCG(fillColor));
}

- (void)setStrokeColor:(CGColorRef)strokeColor {
    %orig(ReplaceIfBrandPinkCG(strokeColor));
}

%end

%hook CAGradientLayer

- (void)setColors:(NSArray *)colors {
    if (!colors || colors.count == 0) {
        %orig;
        return;
    }
    NSMutableArray *newColors = [NSMutableArray arrayWithCapacity:colors.count];
    for (id item in colors) {
        CGColorRef cg = (__bridge CGColorRef)item;
        CGColorRef replaced = ReplaceIfBrandPinkCG(cg);
        [newColors addObject:(__bridge id)replaced];
    }
    %orig(newColors);
}

%end

// 3. Перехват системных UIView, UILabel, UIButton, UISwitch, UIProgressView
%hook UIView

- (void)setBackgroundColor:(UIColor *)color {
    %orig(ReplaceIfBrandPink(color));
}

- (void)setTintColor:(UIColor *)color {
    %orig(ReplaceIfBrandPink(color));
}

%end

%hook UILabel

- (void)setTextColor:(UIColor *)color {
    %orig(ReplaceIfBrandPink(color));
}

%end

%hook UIButton

- (void)setTitleColor:(UIColor *)color forState:(UIControlState)state {
    %orig(ReplaceIfBrandPink(color), state);
}

%end

%hook UISwitch

- (void)setOnTintColor:(UIColor *)color {
    %orig(ReplaceIfBrandPink(color));
}

%end

%hook UIProgressView

- (void)setProgressTintColor:(UIColor *)color {
    %orig(ReplaceIfBrandPink(color));
}

%end

// 4. Перехват атрибутированного текста (хештеги, ссылки, счетчики, никнеймы)
%hook NSAttributedString

- (instancetype)initWithString:(NSString *)str attributes:(NSDictionary<NSAttributedStringKey, id> *)attrs {
    if (attrs && attrs[NSForegroundColorAttributeName]) {
        UIColor *fg = attrs[NSForegroundColorAttributeName];
        if ([fg isKindOfClass:[UIColor class]] && IsTikTokBrandPink(fg)) {
            NSMutableDictionary *newAttrs = [attrs mutableCopy];
            newAttrs[NSForegroundColorAttributeName] = ReplaceIfBrandPink(fg);
            return %orig(str, newAttrs);
        }
    }
    return %orig;
}

%end

%hook NSMutableAttributedString

- (void)addAttribute:(NSAttributedStringKey)name value:(id)value range:(NSRange)range {
    if ([name isEqualToString:NSForegroundColorAttributeName] && [value isKindOfClass:[UIColor class]]) {
        value = ReplaceIfBrandPink((UIColor *)value);
    }
    %orig(name, value, range);
}

- (void)setAttributes:(NSDictionary<NSAttributedStringKey, id> *)attrs range:(NSRange)range {
    if (attrs && attrs[NSForegroundColorAttributeName]) {
        UIColor *fg = attrs[NSForegroundColorAttributeName];
        if ([fg isKindOfClass:[UIColor class]] && IsTikTokBrandPink(fg)) {
            NSMutableDictionary *newAttrs = [attrs mutableCopy];
            newAttrs[NSForegroundColorAttributeName] = ReplaceIfBrandPink(fg);
            %orig(newAttrs, range);
            return;
        }
    }
    %orig;
}

%end

// 5. Жест вызова палитры (тап тремя пальцами в любом месте экрана)
%hook UIWindow

- (void)makeKeyAndVisible {
    %orig;
    static BOOL gestureAdded = NO;
    if (!gestureAdded) {
        UITapGestureRecognizer *threeFingerTap = [[UITapGestureRecognizer alloc]
            initWithTarget:[AccentColorPickerDelegate sharedInstance]
                    action:@selector(presentColorPicker)];
        threeFingerTap.numberOfTouchesRequired = 3;
        threeFingerTap.numberOfTapsRequired = 1;
        [self addGestureRecognizer:threeFingerTap];
        gestureAdded = YES;
    }
}

%end
