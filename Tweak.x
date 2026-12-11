#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSString *const kAccentColorHexKey = @"CustomTikTokAccentHex";
static NSString *const kPlusCustomEnabledKey = @"CustomTikTokPlusEnabled";
static NSString *const kPlusLeftHexKey = @"CustomTikTokPlusLeftHex";
static NSString *const kPlusRightHexKey = @"CustomTikTokPlusRightHex";
static NSString *const kPlusGrad1HexKey = @"CustomTikTokPlusGrad1Hex";
static NSString *const kPlusGrad2HexKey = @"CustomTikTokPlusGrad2Hex";
static NSString *const kPlusBlurAmountKey = @"CustomTikTokPlusBlurAmount";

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
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return @"#33B5E5";
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            lroundf(r * 255), lroundf(g * 255), lroundf(b * 255)];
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
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusCustomEnabledKey] == nil) {
        return YES;
    }
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPlusCustomEnabledKey];
}

static NSString *GetSavedHexOrDefault(NSString *key, NSString *defHex) {
    NSString *val = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    return val ?: defHex;
}

static CGFloat GetPlusBlurAmount(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusBlurAmountKey] == nil) {
        return 0.0;
    }
    return [[NSUserDefaults standardUserDefaults] floatForKey:kPlusBlurAmountKey];
}

// Проверяем, не создаётся ли цвет в стеке вызовов методов огоньков / стриков / чата
static BOOL IsCalledFromStreakOrChatStack(void) {
    NSArray<NSString *> *symbols = [NSThread callStackSymbols];
    NSUInteger limit = MIN(symbols.count, 14);
    for (NSUInteger i = 2; i < limit; i++) {
        NSString *sym = symbols[i];
        if ([sym containsString:@"Streak"] ||
            [sym containsString:@"streak"] ||
            [sym containsString:@"Flame"] ||
            [sym containsString:@"flame"] ||
            [sym containsString:@"Spark"] ||
            [sym containsString:@"Consecutive"] ||
            [sym containsString:@"AWEIM"] ||
            [sym containsString:@"TTKIM"] ||
            [sym containsString:@"ChatCell"]) {
            return YES;
        }
    }
    return NO;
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

// Защита числа огоньков по иерархии view и тексту
static BOOL IsStreakCountView(UIView *view) {
    if (!view) return NO;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        NSString *txt = lbl.text;
        if (txt && txt.length > 0 && txt.length <= 4) {
            NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
            if ([txt rangeOfCharacterFromSet:nonDigits].location == NSNotFound) {
                UIView *p = view.superview;
                for (int d = 0; d < 6 && p != nil; d++) {
                    NSString *pName = NSStringFromClass([p class]);
                    if ([pName containsString:@"Cell"] ||
                        [pName containsString:@"IM"] ||
                        [pName containsString:@"Chat"] ||
                        [pName containsString:@"Relation"] ||
                        [pName containsString:@"Avatar"]) {
                        return YES;
                    }
                    p = p.superview;
                }
            }
        }
    }

    UIView *curr = view;
    for (int depth = 0; depth < 7 && curr != nil; depth++) {
        NSString *clsName = NSStringFromClass([curr class]);
        if ([clsName containsString:@"Streak"] ||
            [clsName containsString:@"Flame"] ||
            [clsName containsString:@"Spark"] ||
            [clsName containsString:@"Fire"] ||
            [clsName containsString:@"Consecutive"] ||
            [clsName containsString:@"AWEIM"]) {
            return YES;
        }
        curr = curr.superview;
    }
    return NO;
}

static BOOL IsLikelyLikeHeartView(UIView *view) {
    UIView *curr = view;
    for (int depth = 0; depth < 6 && curr != nil; depth++) {
        NSString *clsName = NSStringFromClass([curr class]);
        if ([clsName containsString:@"Digg"] ||
            [clsName containsString:@"Like"] ||
            [clsName containsString:@"Heart"]) {
            return YES;
        }
        curr = curr.superview;
    }
    return NO;
}

static UIImage *RecolorLikeHeartOnly(UIImage *image) {
    if (!image || image.size.width < 16 || image.size.height < 16 || image.size.width > 64 || image.size.height > 64) {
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
    CGColorSpaceRelease(colorSpace);
    if (!context) {
        free(rawData);
        return image;
    }

    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImg);
    CGContextRelease(context);

    NSUInteger brandPinkPixels = 0;
    NSUInteger otherColoredPixels = 0;
    NSUInteger visiblePixels = 0;
    size_t totalPixels = width * height;

    for (size_t i = 0; i < totalPixels; i++) {
        size_t idx = i * 4;
        CGFloat a = rawData[idx + 3] / 255.0;
        if (a > 0.30) {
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
    free(rawData);

    if (visiblePixels > 0 &&
        ((double)brandPinkPixels / (double)visiblePixels) >= 0.45 &&
        otherColoredPixels <= (visiblePixels * 0.03)) {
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

// ============================================================================
// Отрисовка кастомной кнопки "+" (скобки + градиентный плюсик + размытие)
// ============================================================================
static UIBezierPath *CreatePlusCrossPath(CGRect bounds, CGFloat armLen, CGFloat thickness) {
    CGFloat cx = CGRectGetMidX(bounds);
    CGFloat cy = CGRectGetMidY(bounds);
    CGFloat halfLen = armLen / 2.0;
    CGFloat halfThick = thickness / 2.0;
    CGFloat corner = halfThick;

    UIBezierPath *horiz = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(cx - halfLen, cy - halfThick, armLen, thickness)
                                                     cornerRadius:corner];
    UIBezierPath *vert = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(cx - halfThick, cy - halfLen, thickness, armLen)
                                                    cornerRadius:corner];
    [horiz appendPath:vert];
    return horiz;
}

static void RenderCustomPlusOverlay(UIView *container, BOOL isPreview) {
    if (!container) return;

    UIView *existingOverlay = [container viewWithTag:998877];
    if (!isPreview && !IsPlusCustomEnabled()) {
        if (existingOverlay) {
            [existingOverlay removeFromSuperview];
        }
        for (UIView *sub in container.subviews) {
            if (sub.tag != 998877) sub.hidden = NO;
        }
        return;
    }

    CGFloat w = container.bounds.size.width;
    CGFloat h = container.bounds.size.height;
    if (w <= 10 || h <= 10) return;

    // Размеры капсулы как в оригинальном TikTok
    CGFloat btnW = isPreview ? w : MIN(44.0, w - 6.0);
    CGFloat btnH = isPreview ? h : MIN(29.0, h - 6.0);
    CGFloat btnX = (w - btnW) / 2.0;
    CGFloat btnY = (h - btnH) / 2.0;
    CGFloat radius = 8.0;
    CGFloat sideOffset = 3.5;

    if (!isPreview) {
        for (UIView *sub in container.subviews) {
            if (sub.tag != 998877) {
                sub.hidden = YES;
            }
        }
    }

    if (existingOverlay) {
        [existingOverlay removeFromSuperview];
    }

    UIView *overlay = [[UIView alloc] initWithFrame:CGRectMake(btnX, btnY, btnW, btnH)];
    overlay.tag = 998877;
    overlay.userInteractionEnabled = NO;
    overlay.backgroundColor = [UIColor clearColor];

    UIColor *leftColor = ColorFromHex(GetSavedHexOrDefault(kPlusLeftHexKey, @"#00D5FF"));
    UIColor *rightColor = ColorFromHex(GetSavedHexOrDefault(kPlusRightHexKey, @"#33B5E5"));
    UIColor *grad1 = ColorFromHex(GetSavedHexOrDefault(kPlusGrad1HexKey, @"#33B5E5"));
    UIColor *grad2 = ColorFromHex(GetSavedHexOrDefault(kPlusGrad2HexKey, @"#00D5FF"));
    CGFloat blurVal = GetPlusBlurAmount();

    CGFloat innerW = btnW - sideOffset * 2.0;

    // Левая скобка
    UIView *leftWing = [[UIView alloc] initWithFrame:CGRectMake(0, 0, innerW, btnH)];
    leftWing.backgroundColor = leftColor;
    leftWing.layer.cornerRadius = radius;
    [overlay addSubview:leftWing];

    // Правая скобка
    UIView *rightWing = [[UIView alloc] initWithFrame:CGRectMake(sideOffset * 2.0, 0, innerW, btnH)];
    rightWing.backgroundColor = rightColor;
    rightWing.layer.cornerRadius = radius;
    [overlay addSubview:rightWing];

    // Центральная капсула
    UIView *centerPill = [[UIView alloc] initWithFrame:CGRectMake(sideOffset, 0, innerW, btnH)];
    BOOL isDark = YES;
    if (@available(iOS 13.0, *)) {
        isDark = (container.traitCollection.userInterfaceStyle != UIUserInterfaceStyleLight);
    }
    centerPill.backgroundColor = isDark ? [UIColor whiteColor] : [UIColor colorWithRed:0.09 green:0.09 blue:0.10 alpha:1.0];
    centerPill.layer.cornerRadius = radius;
    centerPill.clipsToBounds = YES;
    [overlay addSubview:centerPill];

    // Размытие (блюр-подложка внутри центральной капсулы при blurVal > 0)
    if (blurVal > 0.01) {
        UIBlurEffectStyle style = isDark ? UIBlurEffectStyleSystemUltraThinMaterialLight : UIBlurEffectStyleSystemUltraThinMaterialDark;
        UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style]];
        blurView.frame = centerPill.bounds;
        blurView.alpha = MIN(1.0, blurVal);
        [centerPill addSubview:blurView];
    }

    // Градиентный плюсик + мягкое размытое свечение от ползунка
    CGFloat armLen = isPreview ? 15.0 : 11.4;
    CGFloat thick = isPreview ? 2.6 : 2.15;
    UIBezierPath *crossPath = CreatePlusCrossPath(centerPill.bounds, armLen, thick);

    if (blurVal > 0.01) {
        CAShapeLayer *glowLayer = [CAShapeLayer layer];
        glowLayer.frame = centerPill.bounds;
        glowLayer.path = crossPath.CGPath;
        glowLayer.fillColor = grad1.CGColor;
        glowLayer.shadowColor = grad2.CGColor;
        glowLayer.shadowOffset = CGSizeZero;
        glowLayer.shadowRadius = blurVal * 5.5;
        glowLayer.shadowOpacity = MIN(1.0, blurVal * 0.95);
        [centerPill.layer addSublayer:glowLayer];
    }

    CAGradientLayer *gradLayer = [CAGradientLayer layer];
    gradLayer.frame = centerPill.bounds;
    gradLayer.colors = @[(__bridge id)grad1.CGColor, (__bridge id)grad2.CGColor];
    gradLayer.startPoint = CGPointMake(0.25, 0.25);
    gradLayer.endPoint = CGPointMake(0.75, 0.75);

    CAShapeLayer *maskLayer = [CAShapeLayer layer];
    maskLayer.frame = centerPill.bounds;
    maskLayer.path = crossPath.CGPath;
    gradLayer.mask = maskLayer;

    [centerPill.layer addSublayer:gradLayer];
    [container addSubview:overlay];
}

// ============================================================================
// Обновление иерархии интерфейса
// ============================================================================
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
    if (!view || view.tag == 778899 || view.tag == 998877 || IsStreakCountView(view)) return;

    NSString *clsName = NSStringFromClass([view class]);
    if ([clsName isEqualToString:@"AWETabBarPlusButton"] || [clsName containsString:@"TabBarPlusButton"]) {
        RenderCustomPlusOverlay(view, NO);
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

// ============================================================================
// Кастомное меню настроек цвета и кнопки "+"
// ============================================================================
@interface AccentColorSheetViewController : UIViewController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UILabel *hexLabel;
@property (nonatomic, strong) UIButton *customPaletteBtn;
@property (nonatomic, strong) UIView *previewSubscribeBtn;
@property (nonatomic, strong) UIImageView *previewHeartView;
@property (nonatomic, strong) NSMutableArray<UIButton *> *presetButtons;
@property (nonatomic, strong) NSArray<NSString *> *presetHexes;

// Элементы настройки кнопки "+"
@property (nonatomic, strong) UISwitch *plusEnableSwitch;
@property (nonatomic, strong) UIView *plusPreviewHost;
@property (nonatomic, strong) UIButton *plusLeftBtn;
@property (nonatomic, strong) UIButton *plusRightBtn;
@property (nonatomic, strong) UIButton *plusGrad1Btn;
@property (nonatomic, strong) UIButton *plusGrad2Btn;
@property (nonatomic, strong) UISlider *plusBlurSlider;
@property (nonatomic, strong) UILabel *plusBlurValueLabel;
@property (nonatomic, assign) NSInteger activePickerTarget; // 0=Accent, 1=PlusLeft, 2=PlusRight, 3=PlusGrad1, 4=PlusGrad2

@property (nonatomic, copy) void (^onColorChanged)(void);
@end

@implementation AccentColorSheetViewController

- (UIButton *)createColorTileWithTitle:(NSString *)title frame:(CGRect)frame tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = frame;
    btn.backgroundColor = [UIColor colorWithRed:0.18 green:0.18 blue:0.20 alpha:1.0];
    btn.layer.cornerRadius = 10.0;
    btn.tag = tag;
    [btn addTarget:self action:@selector(openPlusColorPicker:) forControlEvents:UIControlEventTouchUpInside];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(10, (frame.size.height - 20) / 2.0, 20, 20)];
    dot.layer.cornerRadius = 10.0;
    dot.layer.borderWidth = 1.5;
    dot.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    dot.userInteractionEnabled = NO;
    dot.tag = 500;
    [btn addSubview:dot];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(38, 0, frame.size.width - 44, frame.size.height)];
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    lbl.userInteractionEnabled = NO;
    [btn addSubview:lbl];

    return btn;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.tag = 778899;
    self.view.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.10 alpha:1.0];

    self.presetHexes = @[
        @"#33B5E5",
        @"#00D5FF",
        @"#866BF2",
        @"#E98BFF",
        @"#00C407",
        @"#00E676",
        @"#FE2C55"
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

    UIScrollView *swatchesScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 68, width, 62)];
    swatchesScroll.showsHorizontalScrollIndicator = NO;
    swatchesScroll.contentInset = UIEdgeInsetsMake(0, pad, 0, pad);
    [scroll addSubview:swatchesScroll];

    CGFloat itemSize = 50.0;
    CGFloat spacing = 14.0;
    CGFloat curX = 0;

    self.customPaletteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.customPaletteBtn.frame = CGRectMake(curX, 6, itemSize, itemSize);
    self.customPaletteBtn.backgroundColor = GetCustomAccentColor();
    self.customPaletteBtn.layer.cornerRadius = 15.0;
    self.customPaletteBtn.tintColor = [UIColor whiteColor];
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium];
        UIImage *paletteIcon = [UIImage systemImageNamed:@"paintpalette" withConfiguration:cfg];
        [self.customPaletteBtn setImage:paletteIcon forState:UIControlStateNormal];
    } else {
        [self.customPaletteBtn setTitle:@"🎨" forState:UIControlStateNormal];
    }
    [self.customPaletteBtn addTarget:self action:@selector(openMainAccentPicker) forControlEvents:UIControlEventTouchUpInside];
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
    swatchesScroll.contentSize = CGSizeMake(curX - spacing, 62);

    UIView *previewCard = [[UIView alloc] initWithFrame:CGRectMake(pad, 140, width - pad * 2, 82)];
    previewCard.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    previewCard.layer.cornerRadius = 16.0;
    [scroll addSubview:previewCard];

    UILabel *previewHint = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, 200, 16)];
    previewHint.text = @"Предпросмотр в интерфейсе";
    previewHint.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    previewHint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [previewCard addSubview:previewHint];

    self.previewSubscribeBtn = [[UIView alloc] initWithFrame:CGRectMake(16, 34, 134, 36)];
    self.previewSubscribeBtn.backgroundColor = GetCustomAccentColor();
    self.previewSubscribeBtn.layer.cornerRadius = 8.0;
    [previewCard addSubview:self.previewSubscribeBtn];

    UILabel *subText = [[UILabel alloc] initWithFrame:self.previewSubscribeBtn.bounds];
    subText.text = @"Подписаться";
    subText.textColor = [UIColor whiteColor];
    subText.font = [UIFont boldSystemFontOfSize:14];
    subText.textAlignment = NSTextAlignmentCenter;
    [self.previewSubscribeBtn addSubview:subText];

    self.previewHeartView = [[UIImageView alloc] initWithFrame:CGRectMake(previewCard.bounds.size.width - 54, 32, 38, 38)];
    self.previewHeartView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewHeartView.tintColor = GetCustomAccentColor();
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *heartCfg = [UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightBold];
        self.previewHeartView.image = [UIImage systemImageNamed:@"heart.fill" withConfiguration:heartCfg];
    }
    [previewCard addSubview:self.previewHeartView];

    // ========================================================================
    // Секция настройки кнопки "+"
    // ========================================================================
    CGFloat plusY = 236.0;
    UIView *plusCard = [[UIView alloc] initWithFrame:CGRectMake(pad, plusY, width - pad * 2, 266)];
    plusCard.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    plusCard.layer.cornerRadius = 16.0;
    [scroll addSubview:plusCard];

    CGFloat cardW = plusCard.bounds.size.width;

    UILabel *plusTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 14, 180, 24)];
    plusTitle.text = @"Кнопка «+»";
    plusTitle.textColor = [UIColor whiteColor];
    plusTitle.font = [UIFont boldSystemFontOfSize:17];
    [plusCard addSubview:plusTitle];

    self.plusEnableSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(cardW - 67, 10, 51, 31)];
    self.plusEnableSwitch.on = IsPlusCustomEnabled();
    self.plusEnableSwitch.onTintColor = GetCustomAccentColor();
    [self.plusEnableSwitch addTarget:self action:@selector(togglePlusCustom:) forControlEvents:UIControlEventValueChanged];
    [plusCard addSubview:self.plusEnableSwitch];

    // Превью кнопки "+"
    self.plusPreviewHost = [[UIView alloc] initWithFrame:CGRectMake((cardW - 58) / 2.0, 48, 58, 38)];
    [plusCard addSubview:self.plusPreviewHost];

    CGFloat tileW = (cardW - 42) / 2.0;
    self.plusLeftBtn = [self createColorTileWithTitle:@"Левая скобка" frame:CGRectMake(16, 100, tileW, 40) tag:1];
    [plusCard addSubview:self.plusLeftBtn];

    self.plusRightBtn = [self createColorTileWithTitle:@"Правая скобка" frame:CGRectMake(16 + tileW + 10, 100, tileW, 40) tag:2];
    [plusCard addSubview:self.plusRightBtn];

    self.plusGrad1Btn = [self createColorTileWithTitle:@"Градиент 1" frame:CGRectMake(16, 148, tileW, 40) tag:3];
    [plusCard addSubview:self.plusGrad1Btn];

    self.plusGrad2Btn = [self createColorTileWithTitle:@"Градиент 2" frame:CGRectMake(16 + tileW + 10, 148, tileW, 40) tag:4];
    [plusCard addSubview:self.plusGrad2Btn];

    UILabel *blurTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 200, 190, 20)];
    blurTitle.text = @"Размытие и свечение «+»";
    blurTitle.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    blurTitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [plusCard addSubview:blurTitle];

    self.plusBlurValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(cardW - 66, 200, 50, 20)];
    self.plusBlurValueLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.plusBlurValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.plusBlurValueLabel.textAlignment = NSTextAlignmentRight;
    [plusCard addSubview:self.plusBlurValueLabel];

    self.plusBlurSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, 224, cardW - 32, 30)];
    self.plusBlurSlider.minimumValue = 0.0;
    self.plusBlurSlider.maximumValue = 1.0;
    self.plusBlurSlider.value = GetPlusBlurAmount();
    self.plusBlurSlider.minimumTrackTintColor = GetCustomAccentColor();
    [self.plusBlurSlider addTarget:self action:@selector(blurSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [plusCard addSubview:self.plusBlurSlider];

    scroll.contentSize = CGSizeMake(width, plusY + 286);
    [self updateSelectionIndicators];
}

- (void)updateTileDot:(UIButton *)btn hex:(NSString *)hex {
    UIView *dot = [btn viewWithTag:500];
    dot.backgroundColor = ColorFromHex(hex);
}

- (void)updateSelectionIndicators {
    UIColor *current = GetCustomAccentColor();
    NSString *currentHex = HexFromColor(current);
    self.hexLabel.text = currentHex;
    self.customPaletteBtn.backgroundColor = current;
    self.previewSubscribeBtn.backgroundColor = current;
    self.previewHeartView.tintColor = current;
    self.plusEnableSwitch.onTintColor = current;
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

    [self updateTileDot:self.plusLeftBtn hex:GetSavedHexOrDefault(kPlusLeftHexKey, @"#00D5FF")];
    [self updateTileDot:self.plusRightBtn hex:GetSavedHexOrDefault(kPlusRightHexKey, @"#33B5E5")];
    [self updateTileDot:self.plusGrad1Btn hex:GetSavedHexOrDefault(kPlusGrad1HexKey, @"#33B5E5")];
    [self updateTileDot:self.plusGrad2Btn hex:GetSavedHexOrDefault(kPlusGrad2HexKey, @"#00D5FF")];

    NSInteger pct = lroundf(GetPlusBlurAmount() * 100.0);
    self.plusBlurValueLabel.text = [NSString stringWithFormat:@"%ld%%", (long)pct];
    RenderCustomPlusOverlay(self.plusPreviewHost, YES);
}

- (void)applyNewColor:(UIColor *)color {
    cachedAccentColor = color;
    NSString *hex = HexFromColor(color);
    [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kAccentColorHexKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    [self updateSelectionIndicators];
    if (self.onColorChanged) {
        self.onColorChanged();
    }
}

- (void)selectPresetColor:(UIButton *)sender {
    NSString *hex = self.presetHexes[sender.tag];
    [self applyNewColor:ColorFromHex(hex)];
}

- (void)togglePlusCustom:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPlusCustomEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self updateSelectionIndicators];
    if (self.onColorChanged) {
        self.onColorChanged();
    }
}

- (void)blurSliderChanged:(UISlider *)sender {
    [[NSUserDefaults standardUserDefaults] setFloat:sender.value forKey:kPlusBlurAmountKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self updateSelectionIndicators];
    if (self.onColorChanged) {
        self.onColorChanged();
    }
}

- (void)presentPickerWithInitialColor:(UIColor *)initColor target:(NSInteger)target {
    if (@available(iOS 14.0, *)) {
        self.activePickerTarget = target;
        UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
        picker.selectedColor = initColor;
        picker.supportsAlpha = NO;
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)openMainAccentPicker {
    [self presentPickerWithInitialColor:GetCustomAccentColor() target:0];
}

- (void)openPlusColorPicker:(UIButton *)sender {
    NSInteger t = sender.tag;
    UIColor *initColor = GetCustomAccentColor();
    if (t == 1) initColor = ColorFromHex(GetSavedHexOrDefault(kPlusLeftHexKey, @"#00D5FF"));
    else if (t == 2) initColor = ColorFromHex(GetSavedHexOrDefault(kPlusRightHexKey, @"#33B5E5"));
    else if (t == 3) initColor = ColorFromHex(GetSavedHexOrDefault(kPlusGrad1HexKey, @"#33B5E5"));
    else if (t == 4) initColor = ColorFromHex(GetSavedHexOrDefault(kPlusGrad2HexKey, @"#00D5FF"));
    [self presentPickerWithInitialColor:initColor target:t];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController API_AVAILABLE(ios(14.0)) {
    UIColor *picked = viewController.selectedColor;
    NSString *hex = HexFromColor(picked);

    if (self.activePickerTarget == 0) {
        [self applyNewColor:picked];
        return;
    } else if (self.activePickerTarget == 1) {
        [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kPlusLeftHexKey];
    } else if (self.activePickerTarget == 2) {
        [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kPlusRightHexKey];
    } else if (self.activePickerTarget == 3) {
        [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kPlusGrad1HexKey];
    } else if (self.activePickerTarget == 4) {
        [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kPlusGrad2HexKey];
    }
    [[NSUserDefaults standardUserDefaults] synchronize];

    [self updateSelectionIndicators];
    if (self.onColorChanged) {
        self.onColorChanged();
    }
}

@end

// ============================================================================
// Контроллер окна и жеста вызова меню
// ============================================================================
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

// ============================================================================
// Хуки и Swizzling
// ============================================================================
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
    if (IsTikTokBrandPinkRGBA(red, green, blue, alpha) && !IsCalledFromStreakOrChatStack()) {
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return [self cc_colorWithRed:red green:green blue:blue alpha:alpha];
}

+ (UIColor *)cc_colorWithDisplayP3Red:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (IsTikTokBrandPinkRGBA(red, green, blue, alpha) && !IsCalledFromStreakOrChatStack()) {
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
    if (IsTikTokBrandPink(orig) && !IsCalledFromStreakOrChatStack()) {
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
    if (IsTikTokBrandCGColor(color) && !IsCalledFromStreakOrChatStack()) {
        CGFloat a = CGColorGetAlpha(color);
        [self cc_setFillColor:[GetCustomAccentColor() colorWithAlphaComponent:a].CGColor];
        return;
    }
    [self cc_setFillColor:color];
}

- (void)cc_setStrokeColor:(CGColorRef)color {
    if (IsTikTokBrandCGColor(color) && !IsCalledFromStreakOrChatStack()) {
        CGFloat a = CGColorGetAlpha(color);
        [self cc_setStrokeColor:[GetCustomAccentColor() colorWithAlphaComponent:a].CGColor];
        return;
    }
    [self cc_setStrokeColor:color];
}
@end

@implementation UIView (CustomAccent)
- (void)cc_setBackgroundColor:(UIColor *)color {
    if (self.tag != 778899 && self.tag != 998877 && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setBackgroundColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setBackgroundColor:color];
}

- (void)cc_setTintColor:(UIColor *)color {
    if (self.tag != 778899 && self.tag != 998877 && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTintColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTintColor:color];
}

- (void)cc_layoutSubviews {
    [self cc_layoutSubviews];
    NSString *clsName = NSStringFromClass([self class]);
    if ([clsName isEqualToString:@"AWETabBarPlusButton"] || [clsName containsString:@"TabBarPlusButton"]) {
        RenderCustomPlusOverlay(self, NO);
    }
}

- (void)cc_didMoveToWindow {
    [self cc_didMoveToWindow];
    if (!self.window || self.tag == 778899 || self.tag == 998877) return;

    NSString *clsName = NSStringFromClass([self class]);
    if ([clsName isEqualToString:@"AWETabBarPlusButton"] || [clsName containsString:@"TabBarPlusButton"]) {
        RenderCustomPlusOverlay(self, NO);
        return;
    }

    if (!IsStreakCountView(self)) {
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
- (void)cc_setTitleColor:(UIColor *)color forState:(UIControlState)state {
    if (!IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTitleColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)] forState:state];
        return;
    }
    [self cc_setTitleColor:color forState:state];
}

- (void)cc_setImage:(UIImage *)image forState:(UIControlState)state {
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
    // Защита от запуска в Procreate и других сторонних приложениях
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
    SwizzleInstanceMethod([UIView class], @selector(layoutSubviews), @selector(cc_layoutSubviews));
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
