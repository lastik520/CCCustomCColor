#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <execinfo.h>
#include <string.h>
#include <stdlib.h>

static NSString *const kAccentColorHexKey = @"CustomTikTokAccentHex";
static UIColor *cachedAccentColor = nil;

static NSString *const kPlusEnabledKey     = @"CustomTikTokPlusEnabled";
static NSString *const kPlusLeftHexKey     = @"CustomTikTokPlusLeftHex";
static NSString *const kPlusRightHexKey    = @"CustomTikTokPlusRightHex";
static NSString *const kPlusCenterHexKey   = @"CustomTikTokPlusCenterHex";
static NSString *const kPlusGradEnabledKey = @"CustomTikTokPlusGradEnabled";
static NSString *const kPlusGrad1HexKey    = @"CustomTikTokPlusGrad1Hex";
static NSString *const kPlusGrad2HexKey    = @"CustomTikTokPlusGrad2Hex";
static NSString *const kPlusBlurKey        = @"CustomTikTokPlusBlur";

static UIImage *rawOriginalPlusImage = nil;
static BOOL gApplyingPlusImage = NO;
static const void *kPlusSigKey = &kPlusSigKey;

#pragma mark - Helpers

// ВАЖНО: используем alloc/init, а не +colorWithRed:..., потому что последний
// подменён свизлом и иначе получилась бы бесконечная рекурсия.
static UIColor *ColorFromHex(NSString *hexString) {
    if (!hexString || hexString.length == 0) return nil;
    unsigned rgbValue = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hexString];
    if ([hexString hasPrefix:@"#"]) {
        scanner.scanLocation = 1;
    }
    [scanner scanHexInt:&rgbValue];
    return [[UIColor alloc] initWithRed:((rgbValue & 0xFF0000) >> 16) / 255.0
                                  green:((rgbValue & 0xFF00) >> 8) / 255.0
                                   blue:(rgbValue & 0xFF) / 255.0
                                  alpha:1.0];
}

static NSString *HexFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return @"#33B5E5";
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            (unsigned long)lroundf((float)(r * 255)),
            (unsigned long)lroundf((float)(g * 255)),
            (unsigned long)lroundf((float)(b * 255))];
}

static UIColor *GetCustomAccentColor(void) {
    if (!cachedAccentColor) {
        NSString *savedHex = [[NSUserDefaults standardUserDefaults] stringForKey:kAccentColorHexKey];
        if (!savedHex) {
            savedHex = @"#33B5E5";
            [[NSUserDefaults standardUserDefaults] setObject:savedHex forKey:kAccentColorHexKey];
        }
        cachedAccentColor = ColorFromHex(savedHex);
    }
    return cachedAccentColor;
}

static BOOL IsPlusCustomEnabled(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusEnabledKey] == nil) return YES;
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPlusEnabledKey];
}

static BOOL IsPlusGradientEnabled(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusGradEnabledKey] == nil) return YES;
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPlusGradEnabledKey];
}

static NSString *GetPlusHex(NSString *key, NSString *fallback) {
    NSString *val = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    return (val && val.length > 0) ? val : fallback;
}

static CGFloat GetPlusBlur(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusBlurKey] == nil) return 0.5;
    return [[NSUserDefaults standardUserDefaults] floatForKey:kPlusBlurKey];
}

#pragma mark - Plus button rendering

// Отрисовка векторной кнопки "+"
static UIImage *RenderCustomVectorPlusImage(CGSize targetSize) {
    if (targetSize.width <= 0 || targetSize.height <= 0) targetSize = CGSizeMake(78, 49);
    UIGraphicsBeginImageContextWithOptions(targetSize, NO, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGFloat logoH = MIN(targetSize.height - 14.0, 31.0);
    CGFloat logoW = logoH * 1.50;
    CGFloat x0 = (targetSize.width - logoW) / 2.0;
    CGFloat y0 = (targetSize.height - logoH) / 2.0;

    UIColor *leftColor   = ColorFromHex(GetPlusHex(kPlusLeftHexKey,   @"#00F2EA"));
    UIColor *rightColor  = ColorFromHex(GetPlusHex(kPlusRightHexKey,  @"#33B5E5"));
    UIColor *centerColor = ColorFromHex(GetPlusHex(kPlusCenterHexKey, @"#FFFFFF"));
    UIColor *grad1Color  = ColorFromHex(GetPlusHex(kPlusGrad1HexKey,  @"#33B5E5"));
    UIColor *grad2Color  = ColorFromHex(GetPlusHex(kPlusGrad2HexKey,  @"#866BF2"));

    CGFloat bracketShift = logoW * 0.082;
    CGFloat cornerR = logoH * 0.34;

    // 1. Левая скобка
    UIBezierPath *leftPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0, y0, logoW - bracketShift, logoH) cornerRadius:cornerR];
    [leftColor setFill];
    [leftPath fill];

    // 2. Правая скобка
    UIBezierPath *rightPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0 + bracketShift, y0, logoW - bracketShift, logoH) cornerRadius:cornerR];
    [rightColor setFill];
    [rightPath fill];

    // 3. Центральная капсула
    CGRect centerRect = CGRectMake(x0 + bracketShift, y0, logoW - bracketShift * 2.0, logoH);
    UIBezierPath *centerPath = [UIBezierPath bezierPathWithRoundedRect:centerRect cornerRadius:cornerR * 0.90];
    [centerColor setFill];
    [centerPath fill];

    // 4. Плюсик (сплошной цвет или градиент)
    CGFloat crossLen = logoH * 0.44;
    CGFloat crossThick = logoH * 0.105;
    CGFloat cx = x0 + logoW / 2.0;
    CGFloat cy = y0 + logoH / 2.0;

    UIBezierPath *plusPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(cx - crossLen / 2.0, cy - crossThick / 2.0, crossLen, crossThick) cornerRadius:crossThick * 0.35];
    [plusPath appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(cx - crossThick / 2.0, cy - crossLen / 2.0, crossThick, crossLen) cornerRadius:crossThick * 0.35]];

    CGContextSaveGState(ctx);
    [plusPath addClip];

    if (IsPlusGradientEnabled()) {
        CGFloat blur = GetPlusBlur();
        CGFloat halfSpread = 0.008 + blur * 0.492;
        CGFloat locations[2] = { 0.5 - halfSpread, 0.5 + halfSpread };
        NSArray *colors = @[ (id)grad1Color.CGColor, (id)grad2Color.CGColor ];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, locations);
        CGContextDrawLinearGradient(ctx, gradient,
                                    CGPointMake(cx - crossLen / 2.0, cy),
                                    CGPointMake(cx + crossLen / 2.0, cy),
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
    } else {
        [grad1Color setFill];
        [plusPath fill];
    }
    CGContextRestoreGState(ctx);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// Подпись текущего стиля, чтобы не перерисовывать картинку на каждый layoutSubviews
static NSString *PlusStyleSignature(CGSize size) {
    return [NSString stringWithFormat:@"%.0fx%.0f|%d|%@|%@|%@|%@|%@|%.3f",
            size.width, size.height,
            IsPlusGradientEnabled(),
            GetPlusHex(kPlusLeftHexKey,   @"#00F2EA"),
            GetPlusHex(kPlusRightHexKey,  @"#33B5E5"),
            GetPlusHex(kPlusCenterHexKey, @"#FFFFFF"),
            GetPlusHex(kPlusGrad1HexKey,  @"#33B5E5"),
            GetPlusHex(kPlusGrad2HexKey,  @"#866BF2"),
            GetPlusBlur()];
}

static void UpdatePlusButtonAppearance(UIButton *btn) {
    if (!btn) return;
    BOOL enabled = IsPlusCustomEnabled();
    NSString *sig = enabled ? PlusStyleSignature(btn.bounds.size) : @"off";
    NSString *old = objc_getAssociatedObject(btn, kPlusSigKey);
    if ([old isEqualToString:sig]) return;

    UIImage *img = enabled ? RenderCustomVectorPlusImage(btn.bounds.size) : rawOriginalPlusImage;
    if (!img) return;

    gApplyingPlusImage = YES;
    [btn setImage:img forState:UIControlStateNormal];
    [btn setImage:img forState:UIControlStateHighlighted];
    [btn setImage:img forState:UIControlStateSelected];
    gApplyingPlusImage = NO;

    objc_setAssociatedObject(btn, kPlusSigKey, sig, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

#pragma mark - Brand pink detection

static BOOL IsTikTokBrandPinkRGBA(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (a < 0.35) return NO;
    BOOL isRedDominant = (r >= 0.78 && r <= 1.0);
    BOOL isGreenLow    = (g >= 0.02 && g <= 0.38);
    BOOL isBluePinkish = (b >= 0.16 && b <= 0.52);
    BOOL isPinkRatio   = (r - g >= 0.50) && (b >= g * 0.85);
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

// Защита числа огоньков (стриков) от перекрашивания
static BOOL IsCalledFromStreakOrChatStack(void) {
    void *callstack[12];
    int frames = backtrace(callstack, 12);
    char **strs = backtrace_symbols(callstack, frames);
    BOOL isStreak = NO;
    if (strs) {
        for (int i = 2; i < frames; i++) {
            if (strstr(strs[i], "Streak") ||
                strstr(strs[i], "Flame") ||
                strstr(strs[i], "Spark") ||
                strstr(strs[i], "Consecutive") ||
                strstr(strs[i], "AWEIM")) {
                isStreak = YES;
                break;
            }
        }
        free(strs);
    }
    return isStreak;
}

static BOOL IsStreakCountView(UIView *view) {
    if (!view) return NO;
    if ([view isKindOfClass:[UILabel class]]) {
        NSString *txt = ((UILabel *)view).text;
        if (txt && txt.length > 0 && txt.length <= 4) {
            NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
            if ([txt rangeOfCharacterFromSet:nonDigits].location == NSNotFound) {
                UIView *parent = view.superview;
                for (int d = 0; d < 6 && parent != nil; d++) {
                    NSString *pName = NSStringFromClass([parent class]);
                    if ([pName containsString:@"IM"] ||
                        [pName containsString:@"Chat"] ||
                        [pName containsString:@"Inbox"] ||
                        [pName containsString:@"Cell"]) {
                        return YES;
                    }
                    parent = parent.superview;
                }
            }
        }
    }
    UIView *curr = view;
    for (int depth = 0; depth < 8 && curr != nil; depth++) {
        NSString *clsName = NSStringFromClass([curr class]);
        if ([clsName containsString:@"Streak"] ||
            [clsName containsString:@"Flame"] ||
            [clsName containsString:@"Spark"] ||
            [clsName containsString:@"Fire"] ||
            [clsName containsString:@"Consecutive"]) {
            return YES;
        }
        curr = curr.superview;
    }
    return NO;
}

// Точечная перекраска сердечек лайков и значка "Нравится автору"
static BOOL IsLikelyLikeHeartView(UIView *view) {
    UIView *curr = view;
    for (int depth = 0; depth < 6 && curr != nil; depth++) {
        NSString *clsName = NSStringFromClass([curr class]);
        if ([clsName containsString:@"Digg"] ||
            [clsName containsString:@"Like"] ||
            [clsName containsString:@"Heart"] ||
            [clsName containsString:@"Author"] ||
            [clsName containsString:@"Comment"]) {
            return YES;
        }
        curr = curr.superview;
    }
    return NO;
}

static UIImage *RecolorLikeHeartOnly(UIImage *image) {
    if (!image || image.size.width < 8 || image.size.height < 8 ||
        image.size.width > 64 || image.size.height > 64) {
        return image;
    }
    CGImageRef cgImg = image.CGImage;
    if (!cgImg) return image;

    size_t width = CGImageGetWidth(cgImg);
    size_t height = CGImageGetHeight(cgImg);
    if (width == 0 || height == 0 || width > 220 || height > 220) return image;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    unsigned char *rawData = (unsigned char *)calloc(height * width * 4, sizeof(unsigned char));
    if (!rawData) {
        CGColorSpaceRelease(colorSpace);
        return image;
    }
    CGContextRef context = CGBitmapContextCreate(rawData, width, height, 8, width * 4, colorSpace,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!context) {
        free(rawData);
        CGColorSpaceRelease(colorSpace);
        return image;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImg);

    NSUInteger brandPinkPixels = 0;
    NSUInteger otherColoredPixels = 0;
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
                brandPinkPixels++;
            } else {
                CGFloat maxC = MAX(r, MAX(g, b));
                CGFloat minC = MIN(r, MIN(g, b));
                if ((maxC - minC) > 0.24) {
                    otherColoredPixels++;
                }
            }
        }
    }

    if (visiblePixels > 0 &&
        ((double)brandPinkPixels / (double)visiblePixels) >= 0.18 &&
        otherColoredPixels <= (visiblePixels * 0.04)) {

        CGFloat tr = 0, tg = 0, tb = 0, ta = 1;
        [GetCustomAccentColor() getRed:&tr green:&tg blue:&tb alpha:&ta];

        for (size_t i = 0; i < totalPixels; i++) {
            size_t idx = i * 4;
            CGFloat a = rawData[idx + 3] / 255.0;
            if (a > 0.05) {
                CGFloat r = (rawData[idx] / 255.0) / a;
                CGFloat g = (rawData[idx + 1] / 255.0) / a;
                if (r > g + 0.25 && r > 0.35) {
                    rawData[idx]     = (unsigned char)lroundf((float)(tr * a * 255.0));
                    rawData[idx + 1] = (unsigned char)lroundf((float)(tg * a * 255.0));
                    rawData[idx + 2] = (unsigned char)lroundf((float)(tb * a * 255.0));
                }
            }
        }

        CGImageRef newCgImg = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        CGColorSpaceRelease(colorSpace);
        free(rawData);
        if (newCgImg) {
            UIImage *tinted = [UIImage imageWithCGImage:newCgImg scale:image.scale orientation:image.imageOrientation];
            CGImageRelease(newCgImg);
            return [tinted imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        }
        return image;
    }

    CGContextRelease(context);
    CGColorSpaceRelease(colorSpace);
    free(rawData);
    return image;
}

#pragma mark - Hierarchy refresh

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
    if (!view || view.tag == 778899 || IsStreakCountView(view)) return;

    if ([NSStringFromClass([view class]) isEqualToString:@"AWETabBarPlusButton"] &&
        [view isKindOfClass:[UIButton class]]) {
        UpdatePlusButtonAppearance((UIButton *)view);
        return;
    }

    if (IsTikTokBrandPink(view.backgroundColor)) {
        CGFloat a = CGColorGetAlpha(view.backgroundColor.CGColor);
        view.backgroundColor = [GetCustomAccentColor() colorWithAlphaComponent:a];
    }
    if (IsTikTokBrandPink(view.tintColor)) {
        CGFloat a = CGColorGetAlpha(view.tintColor.CGColor);
        view.tintColor = [GetCustomAccentColor() colorWithAlphaComponent:a];
    }
    if ([view isKindOfClass:[UIImageView class]] && IsLikelyLikeHeartView(view)) {
        UIImageView *iv = (UIImageView *)view;
        if (iv.image) {
            UIImage *recolored = RecolorLikeHeartOnly(iv.image);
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
            if (IsLikelyLikeHeartView(btn)) {
                UIImage *btnImg = [btn imageForState:states[i]];
                if (btnImg) {
                    UIImage *recoloredBtnImg = RecolorLikeHeartOnly(btnImg);
                    if (recoloredBtnImg != btnImg) {
                        [btn setImage:recoloredBtnImg forState:states[i]];
                    }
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

#pragma mark - Settings sheet

@interface AccentColorSheetViewController : UIViewController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UILabel *hexLabel;
@property (nonatomic, strong) UIButton *customPaletteBtn;
@property (nonatomic, strong) UIView *previewSubscribeBtn;
@property (nonatomic, strong) UIImageView *previewHeartView;
@property (nonatomic, strong) NSMutableArray<UIButton *> *presetButtons;
@property (nonatomic, strong) NSArray<NSString *> *presetHexes;
@property (nonatomic, strong) UISwitch *plusToggleSwitch;
@property (nonatomic, strong) UISwitch *plusGradToggleSwitch;
@property (nonatomic, strong) UIImageView *plusPreviewImageView;
@property (nonatomic, strong) UIView *plusLeftDot;
@property (nonatomic, strong) UIView *plusRightDot;
@property (nonatomic, strong) UIView *plusCenterDot;
@property (nonatomic, strong) UIView *plusGrad1Dot;
@property (nonatomic, strong) UIView *plusGrad2Dot;
@property (nonatomic, strong) UISlider *plusBlurSlider;
@property (nonatomic, strong) UILabel *plusBlurValueLabel;
@property (nonatomic, assign) NSInteger activePickerTarget;
@property (nonatomic, copy) void (^onColorChanged)(void);
@end

@implementation AccentColorSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.tag = 778899;
    self.view.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.10 alpha:1.0];

    self.presetHexes = @[
        @"#33B5E5", @"#00D5FF", @"#866BF2", @"#E98BFF", @"#00C407", @"#00E676", @"#FE2C55"
    ];
    self.presetButtons = [NSMutableArray array];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:scroll];

    CGFloat pad = 20.0;
    CGFloat width = self.view.bounds.size.width;
    if (width <= 0) width = [UIScreen mainScreen].bounds.size.width;

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((width - 40) / 2.0, 10, 40, 5)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.35 alpha:1.0];
    grabber.layer.cornerRadius = 2.5;
    [scroll addSubview:grabber];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(pad, 28, width - pad * 2 - 100, 26)];
    titleLabel.text = @"Акцентный цвет";
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont boldSystemFontOfSize:20];
    [scroll addSubview:titleLabel];

    self.hexLabel = [[UILabel alloc] initWithFrame:CGRectMake(width - pad - 100, 28, 100, 26)];
    self.hexLabel.text = HexFromColor(GetCustomAccentColor());
    self.hexLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.hexLabel.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightSemibold];
    self.hexLabel.textAlignment = NSTextAlignmentRight;
    [scroll addSubview:self.hexLabel];

    UIScrollView *swatchesScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 66, width, 64)];
    swatchesScroll.showsHorizontalScrollIndicator = NO;
    swatchesScroll.contentInset = UIEdgeInsetsMake(0, pad, 0, pad);
    [scroll addSubview:swatchesScroll];

    CGFloat itemSize = 52.0;
    CGFloat spacing = 14.0;
    CGFloat curX = 0;

    self.customPaletteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.customPaletteBtn.frame = CGRectMake(curX, 6, itemSize, itemSize);
    self.customPaletteBtn.backgroundColor = GetCustomAccentColor();
    self.customPaletteBtn.layer.cornerRadius = 15.0;
    self.customPaletteBtn.tintColor = [UIColor whiteColor];
    self.customPaletteBtn.tag = 0;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium];
        [self.customPaletteBtn setImage:[UIImage systemImageNamed:@"paintpalette" withConfiguration:cfg] forState:UIControlStateNormal];
    }
    [self.customPaletteBtn addTarget:self action:@selector(openPickerForButton:) forControlEvents:UIControlEventTouchUpInside];
    [swatchesScroll addSubview:self.customPaletteBtn];

    curX += itemSize + spacing;

    for (NSInteger i = 0; i < (NSInteger)self.presetHexes.count; i++) {
        NSString *hex = self.presetHexes[i];
        UIButton *circle = [UIButton buttonWithType:UIButtonTypeCustom];
        circle.frame = CGRectMake(curX, 6, itemSize, itemSize);
        circle.backgroundColor = ColorFromHex(hex);
        circle.layer.cornerRadius = itemSize / 2.0;
        circle.tag = i;
        [circle addTarget:self action:@selector(selectPresetColor:) forControlEvents:UIControlEventTouchUpInside];
        [swatchesScroll addSubview:circle];
        [self.presetButtons addObject:circle];
        curX += itemSize + spacing;
    }
    swatchesScroll.contentSize = CGSizeMake(curX - spacing, 64);

    // Карточка предпросмотра акцента
    UIView *previewCard = [[UIView alloc] initWithFrame:CGRectMake(pad, 142, width - pad * 2, 78)];
    previewCard.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    previewCard.layer.cornerRadius = 16.0;
    [scroll addSubview:previewCard];

    UILabel *previewHint = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, 200, 16)];
    previewHint.text = @"Предпросмотр акцента";
    previewHint.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    previewHint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [previewCard addSubview:previewHint];

    self.previewSubscribeBtn = [[UIView alloc] initWithFrame:CGRectMake(16, 32, 134, 34)];
    self.previewSubscribeBtn.backgroundColor = GetCustomAccentColor();
    self.previewSubscribeBtn.layer.cornerRadius = 8.0;
    [previewCard addSubview:self.previewSubscribeBtn];

    UILabel *subText = [[UILabel alloc] initWithFrame:self.previewSubscribeBtn.bounds];
    subText.text = @"Подписаться";
    subText.textColor = [UIColor whiteColor];
    subText.font = [UIFont boldSystemFontOfSize:14];
    subText.textAlignment = NSTextAlignmentCenter;
    [self.previewSubscribeBtn addSubview:subText];

    self.previewHeartView = [[UIImageView alloc] initWithFrame:CGRectMake(previewCard.bounds.size.width - 52, 30, 36, 36)];
    self.previewHeartView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewHeartView.tintColor = GetCustomAccentColor();
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *heartCfg = [UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightBold];
        self.previewHeartView.image = [UIImage systemImageNamed:@"heart.fill" withConfiguration:heartCfg];
    }
    [previewCard addSubview:self.previewHeartView];

    // Заголовок секции кнопки "+"
    UILabel *plusSectionTitle = [[UILabel alloc] initWithFrame:CGRectMake(pad, 238, width - pad * 2, 26)];
    plusSectionTitle.text = @"Кнопка «+»";
    plusSectionTitle.textColor = [UIColor whiteColor];
    plusSectionTitle.font = [UIFont boldSystemFontOfSize:20];
    [scroll addSubview:plusSectionTitle];

    // Вертикальная карточка настроек кнопки "+"
    CGFloat cardW = width - pad * 2;
    CGFloat plusCardY = 274.0;
    CGFloat rowH = 50.0;
    CGFloat curY = 0;

    UIView *plusCard = [[UIView alloc] initWithFrame:CGRectMake(pad, plusCardY, cardW, 520)];
    plusCard.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    plusCard.layer.cornerRadius = 16.0;
    [scroll addSubview:plusCard];

    // Превью кнопки "+"
    UIView *plusPreviewBox = [[UIView alloc] initWithFrame:CGRectMake(16, 14, cardW - 32, 64)];
    plusPreviewBox.backgroundColor = [UIColor blackColor];
    plusPreviewBox.layer.cornerRadius = 12.0;
    [plusCard addSubview:plusPreviewBox];

    self.plusPreviewImageView = [[UIImageView alloc] initWithFrame:CGRectMake((plusPreviewBox.bounds.size.width - 78) / 2.0, (64 - 49) / 2.0, 78, 49)];
    self.plusPreviewImageView.contentMode = UIViewContentModeCenter;
    [plusPreviewBox addSubview:self.plusPreviewImageView];

    curY = 88.0;

    self.plusToggleSwitch = [self addSwitchRowToCard:plusCard y:curY width:cardW title:@"Заменить кнопку «+»" isOn:IsPlusCustomEnabled() action:@selector(togglePlusChanged:)];
    curY += rowH;

    self.plusLeftDot = [self addColorRowToCard:plusCard y:curY width:cardW title:@"Левая скобка" tag:1];
    curY += rowH;

    self.plusRightDot = [self addColorRowToCard:plusCard y:curY width:cardW title:@"Правая скобка" tag:2];
    curY += rowH;

    self.plusCenterDot = [self addColorRowToCard:plusCard y:curY width:cardW title:@"Центр кнопки" tag:3];
    curY += rowH;

    self.plusGradToggleSwitch = [self addSwitchRowToCard:plusCard y:curY width:cardW title:@"Градиент на плюсике" isOn:IsPlusGradientEnabled() action:@selector(togglePlusGradChanged:)];
    curY += rowH;

    self.plusGrad1Dot = [self addColorRowToCard:plusCard y:curY width:cardW title:@"Цвет плюсика (основной / 1)" tag:4];
    curY += rowH;

    self.plusGrad2Dot = [self addColorRowToCard:plusCard y:curY width:cardW title:@"Цвет плюсика (второй для градиента)" tag:5];
    curY += rowH;

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(16, curY, cardW - 32, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1.0];
    [plusCard addSubview:sep];

    UILabel *blurTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, curY + 10, cardW - 90, 20)];
    blurTitle.text = @"Размытие стыка градиента";
    blurTitle.textColor = [UIColor whiteColor];
    blurTitle.font = [UIFont systemFontOfSize:15];
    [plusCard addSubview:blurTitle];

    self.plusBlurValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(cardW - 66, curY + 10, 50, 20)];
    self.plusBlurValueLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    self.plusBlurValueLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightSemibold];
    self.plusBlurValueLabel.textAlignment = NSTextAlignmentRight;
    [plusCard addSubview:self.plusBlurValueLabel];

    self.plusBlurSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, curY + 36, cardW - 32, 30)];
    self.plusBlurSlider.minimumValue = 0.0;
    self.plusBlurSlider.maximumValue = 1.0;
    self.plusBlurSlider.value = GetPlusBlur();
    [self.plusBlurSlider addTarget:self action:@selector(blurSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [plusCard addSubview:self.plusBlurSlider];

    curY += 76.0;
    plusCard.frame = CGRectMake(pad, plusCardY, cardW, curY);
    scroll.contentSize = CGSizeMake(width, plusCardY + curY + 34);

    [self updateSelectionIndicators];
}

- (UISwitch *)addSwitchRowToCard:(UIView *)card y:(CGFloat)y width:(CGFloat)w title:(NSString *)title isOn:(BOOL)isOn action:(SEL)action {
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(16, y, w - 32, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1.0];
    [card addSubview:sep];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16, y + 13, w - 85, 24)];
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:15];
    [card addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 67, y + 9.5, 51, 31)];
    sw.on = isOn;
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [card addSubview:sw];
    return sw;
}

- (UIView *)addColorRowToCard:(UIView *)card y:(CGFloat)y width:(CGFloat)w title:(NSString *)title tag:(NSInteger)tag {
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(16, y, w - 32, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1.0];
    [card addSubview:sep];

    UIButton *rowBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    rowBtn.frame = CGRectMake(0, y, w, 50);
    rowBtn.tag = tag;
    [rowBtn addTarget:self action:@selector(openPickerForButton:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:rowBtn];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 13, w - 76, 24)];
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:15];
    lbl.userInteractionEnabled = NO;
    [rowBtn addSubview:lbl];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(w - 46, 10, 30, 30)];
    dot.layer.cornerRadius = 15.0;
    dot.layer.borderWidth = 2.0;
    dot.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1.0].CGColor;
    dot.userInteractionEnabled = NO;
    [rowBtn addSubview:dot];

    return dot;
}

- (void)updateSelectionIndicators {
    UIColor *current = GetCustomAccentColor();
    NSString *currentHex = HexFromColor(current);
    self.hexLabel.text = currentHex;
    self.customPaletteBtn.backgroundColor = current;
    self.previewSubscribeBtn.backgroundColor = current;
    self.previewHeartView.tintColor = current;
    self.plusToggleSwitch.onTintColor = current;
    self.plusGradToggleSwitch.onTintColor = current;
    self.plusBlurSlider.minimumTrackTintColor = current;

    for (NSInteger i = 0; i < (NSInteger)self.presetButtons.count; i++) {
        UIButton *btn = self.presetButtons[i];
        NSString *hex = self.presetHexes[i];
        if ([hex caseInsensitiveCompare:currentHex] == NSOrderedSame) {
            btn.layer.borderWidth = 3.0;
            btn.layer.borderColor = [UIColor whiteColor].CGColor;
        } else {
            btn.layer.borderWidth = 0.0;
        }
    }

    self.plusLeftDot.backgroundColor   = ColorFromHex(GetPlusHex(kPlusLeftHexKey,   @"#00F2EA"));
    self.plusRightDot.backgroundColor  = ColorFromHex(GetPlusHex(kPlusRightHexKey,  @"#33B5E5"));
    self.plusCenterDot.backgroundColor = ColorFromHex(GetPlusHex(kPlusCenterHexKey, @"#FFFFFF"));
    self.plusGrad1Dot.backgroundColor  = ColorFromHex(GetPlusHex(kPlusGrad1HexKey,  @"#33B5E5"));
    self.plusGrad2Dot.backgroundColor  = ColorFromHex(GetPlusHex(kPlusGrad2HexKey,  @"#866BF2"));

    CGFloat blur = GetPlusBlur();
    self.plusBlurValueLabel.text = [NSString stringWithFormat:@"%ld%%", (long)lroundf((float)(blur * 100))];
    self.plusPreviewImageView.image = RenderCustomVectorPlusImage(CGSizeMake(78, 49));
}

- (void)applyNewAccentColor:(UIColor *)color {
    cachedAccentColor = color;
    NSString *hex = HexFromColor(color);
    [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kAccentColorHexKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    [self updateSelectionIndicators];
    if (self.onColorChanged) self.onColorChanged();
}

- (void)selectPresetColor:(UIButton *)sender {
    [self applyNewAccentColor:ColorFromHex(self.presetHexes[sender.tag])];
}

- (void)togglePlusChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPlusEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self updateSelectionIndicators];
    if (self.onColorChanged) self.onColorChanged();
}

- (void)togglePlusGradChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPlusGradEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self updateSelectionIndicators];
    if (self.onColorChanged) self.onColorChanged();
}

- (void)blurSliderChanged:(UISlider *)sender {
    [[NSUserDefaults standardUserDefaults] setFloat:sender.value forKey:kPlusBlurKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self updateSelectionIndicators];
    if (self.onColorChanged) self.onColorChanged();
}

- (void)openPickerForButton:(UIButton *)sender {
    self.activePickerTarget = sender.tag;
    if (@available(iOS 14.0, *)) {
        UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
        switch (sender.tag) {
            case 1:  picker.selectedColor = ColorFromHex(GetPlusHex(kPlusLeftHexKey,   @"#00F2EA")); break;
            case 2:  picker.selectedColor = ColorFromHex(GetPlusHex(kPlusRightHexKey,  @"#33B5E5")); break;
            case 3:  picker.selectedColor = ColorFromHex(GetPlusHex(kPlusCenterHexKey, @"#FFFFFF")); break;
            case 4:  picker.selectedColor = ColorFromHex(GetPlusHex(kPlusGrad1HexKey,  @"#33B5E5")); break;
            case 5:  picker.selectedColor = ColorFromHex(GetPlusHex(kPlusGrad2HexKey,  @"#866BF2")); break;
            default: picker.selectedColor = GetCustomAccentColor(); break;
        }
        picker.supportsAlpha = NO;
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    UIColor *picked = viewController.selectedColor;
    NSString *hex = HexFromColor(picked);

    if (self.activePickerTarget == 0) {
        [self applyNewAccentColor:picked];
        return;
    }

    NSString *targetKey = kPlusLeftHexKey;
    if (self.activePickerTarget == 2) targetKey = kPlusRightHexKey;
    else if (self.activePickerTarget == 3) targetKey = kPlusCenterHexKey;
    else if (self.activePickerTarget == 4) targetKey = kPlusGrad1HexKey;
    else if (self.activePickerTarget == 5) targetKey = kPlusGrad2HexKey;

    [[NSUserDefaults standardUserDefaults] setObject:hex forKey:targetKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self updateSelectionIndicators];
    if (self.onColorChanged) self.onColorChanged();
}

@end

#pragma mark - Controller

@interface AccentColorController : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)sharedInstance;
- (UIWindow *)getActiveWindow;
- (void)attachGestureToWindow:(UIWindow *)window;
- (void)presentCustomSheet;
- (void)refreshAllWindows;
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
        [self presentCustomSheet];
    }
}

- (void)presentCustomSheet {
    UIWindow *keyWindow = [self getActiveWindow];
    UIViewController *rootVC = keyWindow.rootViewController;
    while (rootVC.presentedViewController) {
        rootVC = rootVC.presentedViewController;
    }
    if (!rootVC || [rootVC isKindOfClass:[AccentColorSheetViewController class]]) return;

    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
    [haptic impactOccurred];

    AccentColorSheetViewController *sheetVC = [[AccentColorSheetViewController alloc] init];
    __weak typeof(self) weakSelf = self;
    sheetVC.onColorChanged = ^{
        [weakSelf refreshAllWindows];
    };

    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = sheetVC.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[
                [UISheetPresentationControllerDetent largeDetent],
                [UISheetPresentationControllerDetent mediumDetent]
            ];
            sheet.prefersGrabberVisible = NO;
            sheet.preferredCornerRadius = 24.0;
        }
    }

    [rootVC presentViewController:sheetVC animated:YES completion:nil];
}

@end

#pragma mark - Swizzling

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
        if (IsCalledFromStreakOrChatStack()) {
            return [self cc_colorWithRed:red green:green blue:blue alpha:alpha];
        }
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return [self cc_colorWithRed:red green:green blue:blue alpha:alpha];
}

+ (UIColor *)cc_colorWithDisplayP3Red:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (IsTikTokBrandPinkRGBA(red, green, blue, alpha)) {
        if (IsCalledFromStreakOrChatStack()) {
            return [self cc_colorWithDisplayP3Red:red green:green blue:blue alpha:alpha];
        }
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return [self cc_colorWithDisplayP3Red:red green:green blue:blue alpha:alpha];
}

+ (UIColor *)cc_colorNamed:(NSString *)name {
    if (name && ([name rangeOfString:@"Streak" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                 [name rangeOfString:@"Flame" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                 [name rangeOfString:@"Spark" options:NSCaseInsensitiveSearch].location != NSNotFound)) {
        return [self cc_colorNamed:name];
    }
    UIColor *orig = [self cc_colorNamed:name];
    if (IsTikTokBrandPink(orig)) {
        return GetCustomAccentColor();
    }
    return orig;
}

@end

@implementation UIImageView (CustomAccent)

- (void)cc_setImage:(UIImage *)image {
    if (IsLikelyLikeHeartView(self)) {
        [self cc_setImage:RecolorLikeHeartOnly(image)];
        return;
    }
    [self cc_setImage:image];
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
    if (self.tag != 778899 && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setBackgroundColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setBackgroundColor:color];
}

- (void)cc_setTintColor:(UIColor *)color {
    if (self.tag != 778899 && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTintColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTintColor:color];
}

- (void)cc_didMoveToWindow {
    [self cc_didMoveToWindow];
    if (!self.window || self.tag == 778899 || IsStreakCountView(self)) return;

    if ([NSStringFromClass([self class]) isEqualToString:@"AWETabBarPlusButton"] &&
        [self isKindOfClass:[UIButton class]]) {
        UIButton *plusBtn = (UIButton *)self;
        [plusBtn removeTarget:plusBtn action:@selector(cc_plusTouchDown:) forControlEvents:UIControlEventTouchDown];
        [plusBtn removeTarget:plusBtn action:@selector(cc_plusTouchUp:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        [plusBtn addTarget:plusBtn action:@selector(cc_plusTouchDown:) forControlEvents:UIControlEventTouchDown];
        [plusBtn addTarget:plusBtn action:@selector(cc_plusTouchUp:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        UpdatePlusButtonAppearance(plusBtn);
        return;
    }

    if (IsTikTokBrandPink(self.backgroundColor)) {
        self.backgroundColor = [GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(self.backgroundColor.CGColor)];
    }
    if (IsTikTokBrandPink(self.tintColor)) {
        self.tintColor = [GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(self.tintColor.CGColor)];
    }
    if ([self isKindOfClass:[UIImageView class]] && IsLikelyLikeHeartView(self)) {
        UIImageView *iv = (UIImageView *)self;
        if (iv.image) {
            UIImage *recolored = RecolorLikeHeartOnly(iv.image);
            if (recolored != iv.image) {
                iv.image = recolored;
            }
        }
    }
}

- (void)cc_layoutSubviews {
    [self cc_layoutSubviews];
    if ([NSStringFromClass([self class]) isEqualToString:@"AWETabBarPlusButton"] &&
        [self isKindOfClass:[UIButton class]]) {
        UpdatePlusButtonAppearance((UIButton *)self);
    }
}

@end

@implementation UILabel (CustomAccent)

- (void)cc_setTextColor:(UIColor *)color {
    if (!IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTextColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTextColor:color];
}

@end

@implementation UIButton (CustomAccent)

- (void)cc_plusTouchDown:(UIButton *)sender {
    [UIView animateWithDuration:0.16 delay:0 options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction) animations:^{
        sender.transform = CGAffineTransformMakeScale(1.12, 1.12);
    } completion:nil];
}

- (void)cc_plusTouchUp:(UIButton *)sender {
    [UIView animateWithDuration:0.30 delay:0 usingSpringWithDamping:0.58 initialSpringVelocity:0.8 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        sender.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)cc_setTitleColor:(UIColor *)color forState:(UIControlState)state {
    if (!IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTitleColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)] forState:state];
        return;
    }
    [self cc_setTitleColor:color forState:state];
}

- (void)cc_setImage:(UIImage *)image forState:(UIControlState)state {
    if ([NSStringFromClass([self class]) isEqualToString:@"AWETabBarPlusButton"]) {
        // Наши собственные вызовы пропускаем без изменений
        if (gApplyingPlusImage) {
            [self cc_setImage:image forState:state];
            return;
        }
        // Оригинальная картинка от TikTok: запоминаем и подменяем на свою
        if (image && image.size.width > 40 && image.size.height > 20) {
            rawOriginalPlusImage = image;
            objc_setAssociatedObject(self, kPlusSigKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            UpdatePlusButtonAppearance(self);
            return;
        }
    }
    if (IsLikelyLikeHeartView(self)) {
        [self cc_setImage:RecolorLikeHeartOnly(image) forState:state];
        return;
    }
    [self cc_setImage:image forState:state];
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

#pragma mark - Entry point

__attribute__((constructor))
static void InitCustomAccentTweak(void) {
    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
    if (!bundleID || (![bundleID containsString:@"musically"] && ![bundleID containsString:@"tiktok"])) {
        return;
    }

    SwizzleClassMethod([UIColor class], @selector(colorWithRed:green:blue:alpha:), @selector(cc_colorWithRed:green:blue:alpha:));
    SwizzleClassMethod([UIColor class], @selector(colorWithDisplayP3Red:green:blue:alpha:), @selector(cc_colorWithDisplayP3Red:green:blue:alpha:));
    SwizzleClassMethod([UIColor class], @selector(colorNamed:), @selector(cc_colorNamed:));

    SwizzleInstanceMethod([UIImageView class], @selector(setImage:), @selector(cc_setImage:));
    SwizzleInstanceMethod([CAShapeLayer class], @selector(setFillColor:), @selector(cc_setFillColor:));
    SwizzleInstanceMethod([CAShapeLayer class], @selector(setStrokeColor:), @selector(cc_setStrokeColor:));
    SwizzleInstanceMethod([UIView class], @selector(setBackgroundColor:), @selector(cc_setBackgroundColor:));
    SwizzleInstanceMethod([UIView class], @selector(setTintColor:), @selector(cc_setTintColor:));
    SwizzleInstanceMethod([UIView class], @selector(didMoveToWindow), @selector(cc_didMoveToWindow));
    SwizzleInstanceMethod([UIView class], @selector(layoutSubviews), @selector(cc_layoutSubviews));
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
