#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSString *const kAccentColorHexKey = @"CustomTikTokAccentHex";
static NSString *const kPlusEnabledKey = @"CustomTikTokPlusEnabled";
static NSString *const kPlusLeftHexKey = @"CustomTikTokPlusLeftHex";
static NSString *const kPlusRightHexKey = @"CustomTikTokPlusRightHex";
static NSString *const kPlusCenterHexKey = @"CustomTikTokPlusCenterHex";
static NSString *const kPlusGrad1HexKey = @"CustomTikTokPlusGrad1Hex";
static NSString *const kPlusGrad2HexKey = @"CustomTikTokPlusGrad2Hex";
static NSString *const kPlusBlurKey = @"CustomTikTokPlusBlur";

static UIColor *cachedAccentColor = nil;
static UIImage *rawOriginalPlusImage = nil;

static UIColor *ColorFromHex(NSString *hexString) {
    if (!hexString || hexString.length == 0) return [UIColor colorWithRed:0.2 green:0.71 blue:0.9 alpha:1.0];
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
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return @"#33B5E5";
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            lroundf(r * 255), lroundf(g * 255), lroundf(b * 255)];
}

static void ColorComponentsRGB(UIColor *color, CGFloat *rOut, CGFloat *gOut, CGFloat *bOut) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        const CGFloat *comps = CGColorGetComponents(color.CGColor);
        size_t count = CGColorGetNumberOfComponents(color.CGColor);
        if (count >= 3 && comps) {
            r = comps[0]; g = comps[1]; b = comps[2];
        } else if (count >= 1 && comps) {
            r = g = b = comps[0];
        }
    }
    if (rOut) *rOut = r;
    if (gOut) *gOut = g;
    if (bOut) *bOut = b;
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
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusEnabledKey] == nil) {
        return YES;
    }
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPlusEnabledKey];
}

static NSString *GetPlusHex(NSString *key, NSString *fallback) {
    NSString *val = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    return (val && val.length > 0) ? val : fallback;
}

static CGFloat GetPlusBlur(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusBlurKey] == nil) {
        return 0.5;
    }
    return [[NSUserDefaults standardUserDefaults] floatForKey:kPlusBlurKey];
}

static BOOL IsTikTokBrandPinkRGBA(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (a < 0.35) return NO;
    BOOL isRedDominant = (r >= 0.78 && r <= 1.0);
    BOOL isGreenLow = (g >= 0.02 && g <= 0.38);
    BOOL isBluePinkish = (b >= 0.16 && b <= 0.52);
    BOOL isPinkRatio = (r - g >= 0.50) && (b >= g * 0.85);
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
static BOOL IsStreakCountView(UIView *view) {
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

// Перекраска обычного сердечка лайка И маленького сердечка "Нравится автору" в комментариях
static BOOL IsLikelyLikeHeartView(UIView *view) {
    UIView *curr = view;
    for (int depth = 0; depth < 7 && curr != nil; depth++) {
        NSString *clsName = NSStringFromClass([curr class]);
        if ([clsName containsString:@"Digg"] ||
            [clsName containsString:@"Like"] ||
            [clsName containsString:@"Heart"] ||
            [clsName containsString:@"Author"] ||
            [clsName containsString:@"Creator"] ||
            [clsName containsString:@"Comment"]) {
            return YES;
        }
        curr = curr.superview;
    }
    return NO;
}

static UIImage *RecolorLikeHeartOnly(UIImage *image) {
    if (!image || image.size.width < 8 || image.size.height < 8 || image.size.width > 64 || image.size.height > 64) {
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
                if ((maxC - minC) > 0.22) {
                    otherColoredPixels++;
                }
            }
        }
    }

    // Подходит и для чистого сердечка, и для сердечка автора с чёрной обводкой (pink >= 18%, без посторонних цветов)
    if (visiblePixels > 0 &&
        brandPinkPixels >= 6 &&
        ((double)brandPinkPixels / (double)visiblePixels) >= 0.18 &&
        otherColoredPixels <= (visiblePixels * 0.04)) {

        CGFloat tr = 0, tg = 0, tb = 0;
        ColorComponentsRGB(GetCustomAccentColor(), &tr, &tg, &tb);

        for (size_t i = 0; i < totalPixels; i++) {
            size_t idx = i * 4;
            CGFloat a = rawData[idx + 3] / 255.0;
            if (a > 0.05) {
                CGFloat r = (rawData[idx] / 255.0) / a;
                CGFloat g = (rawData[idx + 1] / 255.0) / a;
                CGFloat b = (rawData[idx + 2] / 255.0) / a;

                // Вычисляем долю красного/розового канала для мягкого смешивания на границе с чёрной обводкой
                CGFloat pinkStrength = (r - MAX(g, b));
                if (r > 0.55 && pinkStrength > 0.20) {
                    CGFloat w = MIN(1.0, MAX(0.0, (pinkStrength - 0.20) / 0.35));
                    CGFloat nr = r * (1.0 - w) + tr * w;
                    CGFloat ng = g * (1.0 - w) + tg * w;
                    CGFloat nb = b * (1.0 - w) + tb * w;

                    rawData[idx]     = (unsigned char)lroundf(MIN(1.0, MAX(0.0, nr)) * a * 255.0);
                    rawData[idx + 1] = (unsigned char)lroundf(MIN(1.0, MAX(0.0, ng)) * a * 255.0);
                    rawData[idx + 2] = (unsigned char)lroundf(MIN(1.0, MAX(0.0, nb)) * a * 255.0);
                }
            }
        }

        CGImageRef newCG = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        CGColorSpaceRelease(colorSpace);
        free(rawData);

        if (newCG) {
            UIImage *tinted = [UIImage imageWithCGImage:newCG scale:image.scale orientation:image.imageOrientation];
            CGImageRelease(newCG);
            return tinted ?: image;
        }
        return image;
    }

    CGContextRelease(context);
    CGColorSpaceRelease(colorSpace);
    free(rawData);
    return image;
}

// Субпиксельная перекраска РОДНОЙ картинки кнопки "+" (100% форма оригинала + плавный антиалиасинг)
static UIImage *RecolorNativePlusButtonImage(UIImage *origImage) {
    if (!origImage || !IsPlusCustomEnabled()) return origImage;
    CGImageRef cgImg = origImage.CGImage;
    if (!cgImg) return origImage;

    size_t width = CGImageGetWidth(cgImg);
    size_t height = CGImageGetHeight(cgImg);
    if (width == 0 || height == 0) return origImage;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    unsigned char *rawData = (unsigned char *)calloc(height * width * 4, sizeof(unsigned char));
    if (!rawData) {
        CGColorSpaceRelease(colorSpace);
        return origImage;
    }

    CGContextRef context = CGBitmapContextCreate(rawData, width, height, 8, width * 4, colorSpace,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!context) {
        free(rawData);
        CGColorSpaceRelease(colorSpace);
        return origImage;
    }

    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImg);

    CGFloat lr = 0, lg = 0, lb = 0;
    ColorComponentsRGB(ColorFromHex(GetPlusHex(kPlusLeftHexKey, @"#00F2EA")), &lr, &lg, &lb);

    CGFloat rr = 0, rg = 0, rb = 0;
    ColorComponentsRGB(ColorFromHex(GetPlusHex(kPlusRightHexKey, @"#33B5E5")), &rr, &rg, &rb);

    CGFloat cr = 1.0, cg = 1.0, cb = 1.0;
    ColorComponentsRGB(ColorFromHex(GetPlusHex(kPlusCenterHexKey, @"#FFFFFF")), &cr, &cg, &cb);

    CGFloat g1r = 0, g1g = 0, g1b = 0;
    ColorComponentsRGB(ColorFromHex(GetPlusHex(kPlusGrad1HexKey, @"#33B5E5")), &g1r, &g1g, &g1b);

    CGFloat g2r = 0, g2g = 0, g2b = 0;
    ColorComponentsRGB(ColorFromHex(GetPlusHex(kPlusGrad2HexKey, @"#866BF2")), &g2r, &g2g, &g2b);

    CGFloat blur = GetPlusBlur(); // 0.0 (чёткий стык 0.49..0.51) -> 1.0 (плавный градиент 0.0..1.0)
    CGFloat halfSpread = 0.008 + blur * 0.492;
    CGFloat edgeStart = 0.5 - halfSpread;
    CGFloat edgeEnd = 0.5 + halfSpread;

    for (size_t y = 0; y < height; y++) {
        for (size_t x = 0; x < width; x++) {
            size_t idx = (y * width + x) * 4;
            CGFloat a = rawData[idx + 3] / 255.0;
            if (a <= 0.01) continue;

            CGFloat r = MIN(1.0, (rawData[idx] / 255.0) / a);
            CGFloat g = MIN(1.0, (rawData[idx + 1] / 255.0) / a);
            CGFloat b = MIN(1.0, (rawData[idx + 2] / 255.0) / a);

            CGFloat nx = (CGFloat)x / (CGFloat)width;
            CGFloat ny = (CGFloat)y / (CGFloat)height;

            // 1. В центральной зоне кнопки (где находится сам плюсик) интерполируем между цветом капсулы и градиентом крестика
            BOOL isInsidePlusZone = (nx > 0.28 && nx < 0.72 && ny > 0.20 && ny < 0.80);
            if (isInsidePlusZone) {
                // Яркость пикселя: 1.0 = чистый фон капсулы, 0.0 = сам тёмный крестик
                CGFloat lum = (r + g + b) / 3.0;
                // Нормализуем от тёмного крестика (~0.10) до светлого фона (~0.98)
                CGFloat bgFactor = MIN(1.0, MAX(0.0, (lum - 0.11) / 0.85));
                CGFloat plusFactor = 1.0 - bgFactor;

                // Позиция вдоль градиента (по горизонтали слева направо по крестику)
                CGFloat gradPos = MIN(1.0, MAX(0.0, (nx - 0.34) / 0.32));
                CGFloat t = 0.0;
                if (gradPos <= edgeStart) {
                    t = 0.0;
                } else if (gradPos >= edgeEnd) {
                    t = 1.0;
                } else {
                    t = (gradPos - edgeStart) / (edgeEnd - edgeStart);
                }

                CGFloat pr = g1r * (1.0 - t) + g2r * t;
                CGFloat pg = g1g * (1.0 - t) + g2g * t;
                CGFloat pb = g1b * (1.0 - t) + g2b * t;

                CGFloat outR = cr * bgFactor + pr * plusFactor;
                CGFloat outG = cg * bgFactor + pg * plusFactor;
                CGFloat outB = cb * bgFactor + pb * plusFactor;

                rawData[idx]     = (unsigned char)lroundf(MIN(1.0, MAX(0.0, outR)) * a * 255.0);
                rawData[idx + 1] = (unsigned char)lroundf(MIN(1.0, MAX(0.0, outG)) * a * 255.0);
                rawData[idx + 2] = (unsigned char)lroundf(MIN(1.0, MAX(0.0, outB)) * a * 255.0);
            } else {
                // 2. Внешняя часть кнопки: линейная декомпозиция на Белый центр + Голубое ушко + Розовое ушко
                // В оригинале: белые пиксели имеют высокий R, G, B; циан имеет низкий R и высокие G, B; розовый имеет высокий R и низкий G.
                CGFloat cyanWeight = MIN(1.0, MAX(0.0, (g - r) / 0.82));
                CGFloat pinkWeight = MIN(1.0, MAX(0.0, (r - g) / 0.82));
                CGFloat whiteWeight = MAX(0.0, 1.0 - cyanWeight - pinkWeight);

                CGFloat outR = cr * whiteWeight + lr * cyanWeight + rr * pinkWeight;
                CGFloat outG = cg * whiteWeight + lg * cyanWeight + rg * pinkWeight;
                CGFloat outB = cb * whiteWeight + lb * cyanWeight + rb * pinkWeight;

                rawData[idx]     = (unsigned char)lroundf(MIN(1.0, MAX(0.0, outR)) * a * 255.0);
                rawData[idx + 1] = (unsigned char)lroundf(MIN(1.0, MAX(0.0, outG)) * a * 255.0);
                rawData[idx + 2] = (unsigned char)lroundf(MIN(1.0, MAX(0.0, outB)) * a * 255.0);
            }
        }
    }

    CGImageRef newCG = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(colorSpace);
    free(rawData);

    if (!newCG) return origImage;
    UIImage *result = [UIImage imageWithCGImage:newCG scale:origImage.scale orientation:origImage.imageOrientation];
    CGImageRelease(newCG);
    return [result imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static void UpdatePlusButtonAppearance(UIButton *btn) {
    if (!btn) return;
    UIImage *curr = [btn imageForState:UIControlStateNormal];
    if (!rawOriginalPlusImage && curr) {
        rawOriginalPlusImage = curr;
    }
    if (!rawOriginalPlusImage) return;

    UIImage *styled = IsPlusCustomEnabled() ? RecolorNativePlusButtonImage(rawOriginalPlusImage) : rawOriginalPlusImage;
    [btn setImage:styled forState:UIControlStateNormal];
    [btn setImage:styled forState:UIControlStateHighlighted];
    [btn setImage:styled forState:UIControlStateSelected];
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
    if (!view || view.tag == 778899 || IsStreakCountView(view)) return;

    if ([NSStringFromClass([view class]) isEqualToString:@"AWETabBarPlusButton"] && [view isKindOfClass:[UIButton class]]) {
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

// Кастомное русскоязычное меню с настройкой акцента и родной кнопки "+"
@interface AccentColorSheetViewController : UIViewController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UILabel *hexLabel;
@property (nonatomic, strong) UIButton *customPaletteBtn;
@property (nonatomic, strong) UIView *previewSubscribeBtn;
@property (nonatomic, strong) UIImageView *previewHeartView;
@property (nonatomic, strong) NSMutableArray<UIButton *> *presetButtons;
@property (nonatomic, strong) NSArray<NSString *> *presetHexes;

// Элементы настройки кнопки "+"
@property (nonatomic, strong) UISwitch *plusToggleSwitch;
@property (nonatomic, strong) UIImageView *plusPreviewImageView;
@property (nonatomic, strong) UIButton *plusLeftBtn;
@property (nonatomic, strong) UIButton *plusRightBtn;
@property (nonatomic, strong) UIButton *plusCenterBtn;
@property (nonatomic, strong) UIButton *plusGrad1Btn;
@property (nonatomic, strong) UIButton *plusGrad2Btn;
@property (nonatomic, strong) UISlider *plusBlurSlider;
@property (nonatomic, strong) UILabel *plusBlurValueLabel;

@property (nonatomic, assign) NSInteger activePickerTarget; // 0 = акцент, 1 = левая, 2 = правая, 3 = центр, 4 = град1, 5 = град2
@property (nonatomic, copy) void (^onColorChanged)(void);
@end

@implementation AccentColorSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.tag = 778899;
    self.view.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.10 alpha:1.0];

    self.presetHexes = @[
        @"#33B5E5", // Основной голубой (выбран по умолчанию)
        @"#00D5FF", // Яркий циан
        @"#866BF2", // Мягкий фиолетовый
        @"#E98BFF", // Нежно-сиреневый
        @"#00C407", // Насыщенный зелёный
        @"#00E676", // Изумрудно-неоновый зелёный
        @"#FE2C55"  // Обычный красный TikTok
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
        UIImage *paletteIcon = [UIImage systemImageNamed:@"paintpalette" withConfiguration:cfg];
        [self.customPaletteBtn setImage:paletteIcon forState:UIControlStateNormal];
    } else {
        [self.customPaletteBtn setTitle:@"🎨" forState:UIControlStateNormal];
    }
    [self.customPaletteBtn addTarget:self action:@selector(openPickerForButton:) forControlEvents:UIControlEventTouchUpInside];
    [swatchesScroll addSubview:self.customPaletteBtn];

    curX += itemSize + spacing;

    for (NSInteger i = 0; i < self.presetHexes.count; i++) {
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

    // Карточка настройки кнопки "+"
    CGFloat plusCardY = 234.0;
    CGFloat plusCardH = 290.0;
    UIView *plusCard = [[UIView alloc] initWithFrame:CGRectMake(pad, plusCardY, width - pad * 2, plusCardH)];
    plusCard.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    plusCard.layer.cornerRadius = 16.0;
    [scroll addSubview:plusCard];

    UILabel *plusTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 14, 180, 24)];
    plusTitle.text = @"Кнопка «+»";
    plusTitle.textColor = [UIColor whiteColor];
    plusTitle.font = [UIFont boldSystemFontOfSize:17];
    [plusCard addSubview:plusTitle];

    self.plusToggleSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(plusCard.bounds.size.width - 67, 10, 51, 31)];
    self.plusToggleSwitch.on = IsPlusCustomEnabled();
    self.plusToggleSwitch.onTintColor = GetCustomAccentColor();
    [self.plusToggleSwitch addTarget:self action:@selector(togglePlusChanged:) forControlEvents:UIControlEventValueChanged];
    [plusCard addSubview:self.plusToggleSwitch];

    // Живой предпросмотр родной кнопки "+" из TikTok
    UIView *plusPreviewBox = [[UIView alloc] initWithFrame:CGRectMake(16, 48, plusCard.bounds.size.width - 32, 62)];
    plusPreviewBox.backgroundColor = [UIColor blackColor];
    plusPreviewBox.layer.cornerRadius = 12.0;
    [plusCard addSubview:plusPreviewBox];

    self.plusPreviewImageView = [[UIImageView alloc] initWithFrame:CGRectMake((plusPreviewBox.bounds.size.width - 78) / 2.0, (62 - 49) / 2.0, 78, 49)];
    self.plusPreviewImageView.contentMode = UIViewContentModeCenter;
    [plusPreviewBox addSubview:self.plusPreviewImageView];

    // 5 кнопок цветов: Левая, Правая, Центр, Град 1, Град 2
    CGFloat innerW = plusCard.bounds.size.width - 32;
    CGFloat btnW = (innerW - 24) / 5.0;
    CGFloat rowY = 122.0;

    self.plusLeftBtn = [self createColorSlotButtonWithFrame:CGRectMake(16, rowY, btnW, 56) title:@"Левая" tag:1];
    [plusCard addSubview:self.plusLeftBtn];

    self.plusRightBtn = [self createColorSlotButtonWithFrame:CGRectMake(16 + (btnW + 6) * 1, rowY, btnW, 56) title:@"Правая" tag:2];
    [plusCard addSubview:self.plusRightBtn];

    self.plusCenterBtn = [self createColorSlotButtonWithFrame:CGRectMake(16 + (btnW + 6) * 2, rowY, btnW, 56) title:@"Центр" tag:3];
    [plusCard addSubview:self.plusCenterBtn];

    self.plusGrad1Btn = [self createColorSlotButtonWithFrame:CGRectMake(16 + (btnW + 6) * 3, rowY, btnW, 56) title:@"Град 1" tag:4];
    [plusCard addSubview:self.plusGrad1Btn];

    self.plusGrad2Btn = [self createColorSlotButtonWithFrame:CGRectMake(16 + (btnW + 6) * 4, rowY, btnW, 56) title:@"Град 2" tag:5];
    [plusCard addSubview:self.plusGrad2Btn];

    // Ползунок размытия стыка градиента
    UILabel *blurTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 192, 220, 20)];
    blurTitle.text = @"Размытие стыка градиента";
    blurTitle.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    blurTitle.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    [plusCard addSubview:blurTitle];

    self.plusBlurValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(plusCard.bounds.size.width - 66, 192, 50, 20)];
    self.plusBlurValueLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    self.plusBlurValueLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.plusBlurValueLabel.textAlignment = NSTextAlignmentRight;
    [plusCard addSubview:self.plusBlurValueLabel];

    self.plusBlurSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, 218, plusCard.bounds.size.width - 32, 30)];
    self.plusBlurSlider.minimumValue = 0.0;
    self.plusBlurSlider.maximumValue = 1.0;
    self.plusBlurSlider.value = GetPlusBlur();
    self.plusBlurSlider.minimumTrackTintColor = GetCustomAccentColor();
    [self.plusBlurSlider addTarget:self action:@selector(blurSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [plusCard addSubview:self.plusBlurSlider];

    UILabel *blurHint = [[UILabel alloc] initWithFrame:CGRectMake(16, 254, plusCard.bounds.size.width - 32, 26)];
    blurHint.text = @"0% — чёткая граница между цветами • 100% — плавный переход";
    blurHint.textColor = [UIColor colorWithWhite:0.45 alpha:1.0];
    blurHint.font = [UIFont systemFontOfSize:11.5];
    [plusCard addSubview:blurHint];

    scroll.contentSize = CGSizeMake(width, plusCardY + plusCardH + 30);
    [self updateSelectionIndicators];
}

- (UIButton *)createColorSlotButtonWithFrame:(CGRect)frame title:(NSString *)title tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = frame;
    btn.tag = tag;
    btn.backgroundColor = [UIColor colorWithRed:0.19 green:0.19 blue:0.22 alpha:1.0];
    btn.layer.cornerRadius = 10.0;

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake((frame.size.width - 24) / 2.0, 8, 24, 24)];
    dot.layer.cornerRadius = 12.0;
    dot.layer.borderWidth = 1.5;
    dot.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1.0].CGColor;
    dot.userInteractionEnabled = NO;
    dot.tag = 901;
    [btn addSubview:dot];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, 35, frame.size.width - 4, 16)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.80 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.userInteractionEnabled = NO;
    [btn addSubview:lbl];

    [btn addTarget:self action:@selector(openPickerForButton:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)updateSelectionIndicators {
    UIColor *current = GetCustomAccentColor();
    NSString *currentHex = HexFromColor(current);
    self.hexLabel.text = currentHex;
    self.customPaletteBtn.backgroundColor = current;
    self.previewSubscribeBtn.backgroundColor = current;
    self.previewHeartView.tintColor = current;
    self.plusToggleSwitch.onTintColor = current;
    self.plusBlurSlider.minimumTrackTintColor = current;

    for (NSInteger i = 0; i < self.presetButtons.count; i++) {
        UIButton *btn = self.presetButtons[i];
        NSString *hex = self.presetHexes[i];
        if ([hex caseInsensitiveCompare:currentHex] == NSOrderedSame) {
            btn.layer.borderWidth = 3.0;
            btn.layer.borderColor = [UIColor whiteColor].CGColor;
        } else {
            btn.layer.borderWidth = 0.0;
        }
    }

    [self.plusLeftBtn viewWithTag:901].backgroundColor = ColorFromHex(GetPlusHex(kPlusLeftHexKey, @"#00F2EA"));
    [self.plusRightBtn viewWithTag:901].backgroundColor = ColorFromHex(GetPlusHex(kPlusRightHexKey, @"#33B5E5"));
    [self.plusCenterBtn viewWithTag:901].backgroundColor = ColorFromHex(GetPlusHex(kPlusCenterHexKey, @"#FFFFFF"));
    [self.plusGrad1Btn viewWithTag:901].backgroundColor = ColorFromHex(GetPlusHex(kPlusGrad1HexKey, @"#33B5E5"));
    [self.plusGrad2Btn viewWithTag:901].backgroundColor = ColorFromHex(GetPlusHex(kPlusGrad2HexKey, @"#866BF2"));

    CGFloat blur = GetPlusBlur();
    self.plusBlurValueLabel.text = [NSString stringWithFormat:@"%ld%%", lroundf(blur * 100)];

    if (rawOriginalPlusImage) {
        self.plusPreviewImageView.image = IsPlusCustomEnabled() ? RecolorNativePlusButtonImage(rawOriginalPlusImage) : rawOriginalPlusImage;
    }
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
    NSString *hex = self.presetHexes[sender.tag];
    [self applyNewAccentColor:ColorFromHex(hex)];
}

- (void)togglePlusChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPlusEnabledKey];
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
            case 1: picker.selectedColor = ColorFromHex(GetPlusHex(kPlusLeftHexKey, @"#00F2EA")); break;
            case 2: picker.selectedColor = ColorFromHex(GetPlusHex(kPlusRightHexKey, @"#33B5E5")); break;
            case 3: picker.selectedColor = ColorFromHex(GetPlusHex(kPlusCenterHexKey, @"#FFFFFF")); break;
            case 4: picker.selectedColor = ColorFromHex(GetPlusHex(kPlusGrad1HexKey, @"#33B5E5")); break;
            case 5: picker.selectedColor = ColorFromHex(GetPlusHex(kPlusGrad2HexKey, @"#866BF2")); break;
            default: picker.selectedColor = GetCustomAccentColor(); break;
        }
        picker.supportsAlpha = NO;
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController API_AVAILABLE(ios(14.0)) {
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
                [UISheetPresentationControllerDetent mediumDetent],
                [UISheetPresentationControllerDetent largeDetent]
            ];
            sheet.prefersGrabberVisible = NO;
            sheet.preferredCornerRadius = 24.0;
        }
    }

    [rootVC presentViewController:sheetVC animated:YES completion:nil];
}

@end

static void SwizzleInstanceMethod(Class cls, SEL origSel, SEL swizSel) {
    if (!cls) return;
    Method origMethod = class_getInstanceMethod(cls, origSel);
    Method swizMethod = class_getInstanceMethod(cls, swizSel);
    if (origMethod && swizMethod) {
        method_exchangeImplementations(origMethod, swizMethod);
    }
}

static void SwizzleClassMethod(Class cls, SEL origSel, SEL swizSel) {
    if (!cls) return;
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
    if (self.window && self.tag != 778899 && !IsStreakCountView(self)) {
        if ([NSStringFromClass([self class]) isEqualToString:@"AWETabBarPlusButton"] && [self isKindOfClass:[UIButton class]]) {
            UIButton *plusBtn = (UIButton *)self;
            UpdatePlusButtonAppearance(plusBtn);
            if (!objc_getAssociatedObject(plusBtn, @selector(cc_plusPressDown))) {
                objc_setAssociatedObject(plusBtn, @selector(cc_plusPressDown), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [plusBtn addTarget:plusBtn action:@selector(cc_plusPressDown) forControlEvents:UIControlEventTouchDown];
                [plusBtn addTarget:plusBtn action:@selector(cc_plusPressUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
            }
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
- (void)cc_plusPressDown {
    [UIView animateWithDuration:0.16 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = CGAffineTransformMakeScale(1.12, 1.12);
    } completion:nil];
}

- (void)cc_plusPressUp {
    [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0.6 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = CGAffineTransformIdentity;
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
        if (image && image.size.width > 40 && image.size.height > 20) {
            rawOriginalPlusImage = image;
            UIImage *styled = IsPlusCustomEnabled() ? RecolorNativePlusButtonImage(image) : image;
            [self cc_setImage:styled forState:state];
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
