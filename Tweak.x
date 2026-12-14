#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// Ключи настроек
static NSString *const kAccentColorHexKey      = @"CustomTikTokAccentHex";
static NSString *const kPlusCustomEnabledKey   = @"CustomPlusEnabled";
static NSString *const kPlusCenterColorKey     = @"CustomPlusCenterHex";
static NSString *const kPlusIconColorKey       = @"CustomPlusIconHex";
static NSString *const kPlusGradEnabledKey     = @"CustomPlusGradEnabled";
static NSString *const kPlusGradColor1Key      = @"CustomPlusGrad3First";
static NSString *const kPlusGradColor2Key      = @"CustomPlusGrad3Middle";
static NSString *const kPlusGradColor3Key      = @"CustomPlusGrad3Last";
static NSString *const kPlusGradAngleKey       = @"CustomPlusGradAngle"; // 0: Горизонталь, 1: Вертикаль, 2: Диагональ
static NSString *const kPlusGradBlurKey        = @"CustomPlusGradBlur";  // 0.0 ... 1.0

static NSString *const kPlusStyle2Key          = @"CustomPlusStyle2";
static NSString *const kPlusLeftColorKey       = @"CustomPlusLeftHex";
static NSString *const kPlusRightColorKey      = @"CustomPlusRightHex";

static NSString *const kAccentUserPresetsKey  = @"CustomTikTokAccentPresets";

static UIColor *cachedAccentColor = nil;
static BOOL pickerIsOpen = NO;
static NSString *const kPlusChangedNotification = @"CustomPlusChanged";
static NSCache *recoloredImageCache = nil;
// метка слоёв мода: внутрь них перекраска акцентом не заходит
static NSString *const kModLayerName = @"SuperBitterModLayer";

#pragma mark - Утилиты цвета и HEX

// ключ настройки для того дизайна, который сейчас включён
static NSString *PlusKey(NSString *key) {
    BOOL second = [[NSUserDefaults standardUserDefaults] boolForKey:kPlusStyle2Key];
    return second ? [key stringByAppendingString:@"_2"] : key;
}

static UIColor *ColorFromHex(NSString *hexString) {
    if (!hexString || hexString.length == 0) return nil;
    NSString *clean = [[hexString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    if ([clean hasPrefix:@"#"]) {
        clean = [clean substringFromIndex:1];
    }
    if (clean.length != 6) return nil;
    unsigned rgbValue = 0;
    NSScanner *scanner = [NSScanner scannerWithString:clean];
    if (![scanner scanHexInt:&rgbValue]) return nil;
    // через CGColor, чтобы перехват акцентного цвета не подменял розовый и красный
    CGFloat comps[4] = { ((rgbValue & 0xFF0000) >> 16) / 255.0, ((rgbValue & 0xFF00) >> 8) / 255.0, (rgbValue & 0xFF) / 255.0, 1.0 };
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef cg = CGColorCreate(space, comps);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    CGColorSpaceRelease(space);
    return color;
}

static NSString *HexFromColor(UIColor *color) {
    if (!color) return @"#FFFFFF";
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        const CGFloat *comps = CGColorGetComponents(color.CGColor);
        size_t count = CGColorGetNumberOfComponents(color.CGColor);
        if (count >= 3) {
            r = comps[0]; g = comps[1]; b = comps[2];
        } else if (count >= 1) {
            r = g = b = comps[0];
        }
    }
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            lroundf(MAX(0, MIN(1, r)) * 255),
            lroundf(MAX(0, MIN(1, g)) * 255),
            lroundf(MAX(0, MIN(1, b)) * 255)];
}

static NSString *GetSavedHex(NSString *key, NSString *fallback) {
    NSString *val = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    if (!val || val.length < 6) {
        [[NSUserDefaults standardUserDefaults] setObject:fallback forKey:key];
        return fallback;
    }
    return val;
}

static UIColor *GetCustomAccentColor(void) {
    if (!cachedAccentColor) {
        NSString *savedHex = GetSavedHex(kAccentColorHexKey, @"#00B0FF");
        cachedAccentColor = ColorFromHex(savedHex) ?: ColorFromHex(@"#00B0FF");
    }
    return cachedAccentColor;
}

static BOOL IsInsideCustomSheet(UIView *view) {
    UIView *curr = view;
    while (curr) {
        if (curr.tag == 778899) return YES;
        curr = curr.superview;
    }
    return NO;
}

static BOOL IsTikTokBrandPinkRGBA(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (a < 0.35) return NO;
    BOOL isRedDominant = (r >= 0.76 && r <= 1.0);
    BOOL isGreenLow = (g >= 0.02 && g <= 0.38);
    BOOL isBluePinkish = (b >= 0.15 && b <= 0.52);
    BOOL isPinkRatio = (r - g >= 0.48) && (b >= g * 0.82);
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

static BOOL IsStreakCountView(UIView *view) {
    UIView *curr = view;
    for (int depth = 0; depth < 7 && curr != nil; depth++) {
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

// Включает маленькие сердечки лайка автора в комментариях
static BOOL IsLikelyLikeHeartView(UIView *view) {
    UIView *curr = view;
    for (int depth = 0; depth < 7 && curr != nil; depth++) {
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

// Поддержка иконок от 6x6 px (лайк автора в комментах) до 64x64 px
static UIImage *RecolorLikeHeartOnly(UIImage *image) {
    if (!image || image.size.width < 6 || image.size.height < 6 || image.size.width > 64 || image.size.height > 64) {
        return image;
    }
    CGImageRef cgImg = image.CGImage;
    if (!cgImg) return image;

    if (!recoloredImageCache) {
        recoloredImageCache = [[NSCache alloc] init];
        recoloredImageCache.countLimit = 80;
    }

    NSString *cacheKey = [NSString stringWithFormat:@"%p_%@", cgImg, HexFromColor(GetCustomAccentColor())];
    UIImage *cachedImg = [recoloredImageCache objectForKey:cacheKey];
    if (cachedImg) return cachedImg;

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
    free(rawData);

    if (visiblePixels > 0 &&
        ((double)brandPinkPixels / (double)visiblePixels) >= 0.40 &&
        otherColoredPixels <= (visiblePixels * 0.04)) {
        UIColor *targetColor = GetCustomAccentColor();
        UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
        CGRect rect = CGRectMake(0, 0, image.size.width, image.size.height);
        [targetColor setFill];
        UIRectFill(rect);
        [image drawInRect:rect blendMode:kCGBlendModeDestinationIn alpha:1.0];
        UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (tinted) {
            [recoloredImageCache setObject:tinted forKey:cacheKey];
            return tinted;
        }
    }

    return image;
}

#pragma mark - Кастомная векторная кнопка Плюс (точная копия без полосок сверху)

// Контуры взяты из icon_no_edge_cropped.svg (viewBox: 52 25.495 129 84.019)
static UIBezierPath *PlusCenterPath(void) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(88.678, 25.495)];
    [p addLineToPoint:CGPointMake(144.332, 25.495)];
    [p addCurveToPoint:CGPointMake(170.492, 51.837) controlPoint1:CGPointMake(160.499, 25.495) controlPoint2:CGPointMake(170.492, 35.558)];
    [p addLineToPoint:CGPointMake(170.492, 83.172)];
    [p addCurveToPoint:CGPointMake(144.332, 109.514) controlPoint1:CGPointMake(170.492, 99.451) controlPoint2:CGPointMake(160.499, 109.514)];
    [p addLineToPoint:CGPointMake(88.678, 109.514)];
    [p addCurveToPoint:CGPointMake(62.518, 83.172) controlPoint1:CGPointMake(72.511, 109.514) controlPoint2:CGPointMake(62.518, 99.451)];
    [p addLineToPoint:CGPointMake(62.518, 51.837)];
    [p addCurveToPoint:CGPointMake(88.678, 25.495) controlPoint1:CGPointMake(62.518, 35.558) controlPoint2:CGPointMake(72.511, 25.495)];
    [p closePath];
    return p;
}

static BOOL IsTikTokPlusButton(UIView *view);
static void SetupCustomPlusOnButton(UIView *btnView);

// Второй дизайн: векторная копия присланной кнопки (рамка: 70 63 773 497)
static UIBezierPath *Plus2Path(CGFloat l, CGFloat r, CGFloat t, CGFloat flatL, CGFloat flatR) {
    CGFloat mid = l + r;  // контур симметричен по горизонтали
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(flatL, t)];
    [p addLineToPoint:CGPointMake(flatR, t)];
    CGFloat d = flatL - l;
    [p addCurveToPoint:CGPointMake(r, 270) controlPoint1:CGPointMake(flatR + d * 0.61, t) controlPoint2:CGPointMake(r, 150)];
    [p addLineToPoint:CGPointMake(r, 355)];
    [p addCurveToPoint:CGPointMake(flatR, 560) controlPoint1:CGPointMake(r, 475) controlPoint2:CGPointMake(flatR + d * 0.61, 560)];
    [p addLineToPoint:CGPointMake(flatL, 560)];
    [p addCurveToPoint:CGPointMake(mid - r, 355) controlPoint1:CGPointMake(flatL - d * 0.61, 560) controlPoint2:CGPointMake(l, 475)];
    [p addLineToPoint:CGPointMake(l, 270)];
    [p addCurveToPoint:CGPointMake(flatL, t) controlPoint1:CGPointMake(l, 150) controlPoint2:CGPointMake(flatL - d * 0.61, t)];
    [p closePath];
    return p;
}

// скобки — ровно видимая часть кнопки, под середину не заходят
static UIBezierPath *PlusLeftPath(void) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(88.678, 25.495)];
    [p addLineToPoint:CGPointMake(76.305, 25.495)];
    [p addCurveToPoint:CGPointMake(52, 49.803) controlPoint1:CGPointMake(62.864, 25.495) controlPoint2:CGPointMake(52, 36.361)];
    [p addLineToPoint:CGPointMake(52, 85.206)];
    [p addCurveToPoint:CGPointMake(76.305, 109.514) controlPoint1:CGPointMake(52, 98.648) controlPoint2:CGPointMake(62.864, 109.514)];
    [p addLineToPoint:CGPointMake(88.678, 109.514)];
    [p addCurveToPoint:CGPointMake(62.518, 83.172) controlPoint1:CGPointMake(72.511, 109.514) controlPoint2:CGPointMake(62.518, 99.451)];
    [p addLineToPoint:CGPointMake(62.518, 51.837)];
    [p addCurveToPoint:CGPointMake(88.678, 25.495) controlPoint1:CGPointMake(62.518, 35.558) controlPoint2:CGPointMake(72.511, 25.495)];
    [p closePath];
    return p;
}

static UIBezierPath *PlusRightPath(void) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(144.322, 25.495)];
    [p addLineToPoint:CGPointMake(156.695, 25.495)];
    [p addCurveToPoint:CGPointMake(181.0, 49.803) controlPoint1:CGPointMake(170.136, 25.495) controlPoint2:CGPointMake(181.0, 36.361)];
    [p addLineToPoint:CGPointMake(181.0, 85.206)];
    [p addCurveToPoint:CGPointMake(156.695, 109.514) controlPoint1:CGPointMake(181.0, 98.648) controlPoint2:CGPointMake(170.136, 109.514)];
    [p addLineToPoint:CGPointMake(144.322, 109.514)];
    [p addCurveToPoint:CGPointMake(170.482, 83.172) controlPoint1:CGPointMake(160.489, 109.514) controlPoint2:CGPointMake(170.482, 99.451)];
    [p addLineToPoint:CGPointMake(170.482, 51.837)];
    [p addCurveToPoint:CGPointMake(144.322, 25.495) controlPoint1:CGPointMake(170.482, 35.558) controlPoint2:CGPointMake(160.489, 25.495)];
    [p closePath];
    return p;
}

static UIBezierPath *Plus2LeftPath(void) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(340, 63)];
    [p addLineToPoint:CGPointMake(285, 65)];
    [p addCurveToPoint:CGPointMake(70, 270) controlPoint1:CGPointMake(153.8, 65) controlPoint2:CGPointMake(70, 150)];
    [p addLineToPoint:CGPointMake(70, 355)];
    [p addCurveToPoint:CGPointMake(285, 560) controlPoint1:CGPointMake(70, 475) controlPoint2:CGPointMake(153.8, 560)];
    [p addLineToPoint:CGPointMake(340, 560)];
    [p addCurveToPoint:CGPointMake(142, 355) controlPoint1:CGPointMake(219.2, 560) controlPoint2:CGPointMake(142, 475)];
    [p addLineToPoint:CGPointMake(142, 270)];
    [p addCurveToPoint:CGPointMake(340, 63) controlPoint1:CGPointMake(142, 150) controlPoint2:CGPointMake(219.2, 63)];
    [p closePath];
    return p;
}

static UIBezierPath *Plus2RightPath(void) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(572, 63)];
    [p addLineToPoint:CGPointMake(627, 65)];
    [p addCurveToPoint:CGPointMake(842, 270) controlPoint1:CGPointMake(758.2, 65) controlPoint2:CGPointMake(842, 150)];
    [p addLineToPoint:CGPointMake(842, 355)];
    [p addCurveToPoint:CGPointMake(627, 560) controlPoint1:CGPointMake(842, 475) controlPoint2:CGPointMake(758.2, 560)];
    [p addLineToPoint:CGPointMake(572, 560)];
    [p addCurveToPoint:CGPointMake(770, 355) controlPoint1:CGPointMake(692.8, 560) controlPoint2:CGPointMake(770, 475)];
    [p addLineToPoint:CGPointMake(770, 270)];
    [p addCurveToPoint:CGPointMake(572, 63) controlPoint1:CGPointMake(770, 150) controlPoint2:CGPointMake(692.8, 63)];
    [p closePath];
    return p;
}

// после swizzle этот метод вызывает оригинальный setFillColor:, без подмены цвета
@interface CAShapeLayer (CustomAccent)
- (void)cc_setFillColor:(CGColorRef)color;
@end

@interface CustomTikTokPlusOverlay : UIView
@property (nonatomic, strong) CALayer *artLayer;
@property (nonatomic, strong) CAShapeLayer *leftLayer;
@property (nonatomic, strong) CAShapeLayer *rightLayer;
@property (nonatomic, strong) CAShapeLayer *centerLayer;
@property (nonatomic, strong) CAGradientLayer *iconLayer;
@property (nonatomic, assign) BOOL secondDesign;
- (void)applyCurrentStyling;
@end

@implementation CustomTikTokPlusOverlay

// Слой-заливка, обрезанный по контуру. Всё в координатах SVG.
- (void)setupLayer:(CALayer *)layer path:(UIBezierPath *)path clip:(CGRect)clip {
    CGRect box = self.artLayer.bounds;
    layer.frame = CGRectIsNull(clip) ? box : CGRectIntersection(box, clip);
    layer.bounds = (CGRect){layer.frame.origin, layer.frame.size};
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.path = path.CGPath;
    layer.mask = mask;
    [self.artLayer addSublayer:layer];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.layer.name = kModLayerName;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(settingsChanged) name:kPlusChangedNotification object:nil];
        self.artLayer = [CALayer layer];
        self.artLayer.anchorPoint = CGPointZero;
        [self.layer addSublayer:self.artLayer];
        [self buildArt];
    }
    return self;
}

- (void)buildArt {
    self.secondDesign = [[NSUserDefaults standardUserDefaults] boolForKey:kPlusStyle2Key];
    [self.artLayer.sublayers.copy makeObjectsPerformSelector:@selector(removeFromSuperlayer)];
    self.artLayer.bounds = self.secondDesign ? CGRectMake(70, 63, 773, 497) : CGRectMake(52, 25.495, 129, 84.019);

    self.leftLayer = [CAShapeLayer layer];
    self.rightLayer = [CAShapeLayer layer];
    self.centerLayer = [CAShapeLayer layer];
    self.iconLayer = [CAGradientLayer layer];

    UIBezierPath *plus;
    CGRect plusBox;
    if (self.secondDesign) {
        self.leftLayer.path = Plus2LeftPath().CGPath;
        self.rightLayer.path = Plus2RightPath().CGPath;
        self.centerLayer.path = Plus2Path(142, 770, 63, 340, 570).CGPath;
        plus = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(329.5, 294, 252, 40) cornerRadius:20];
        [plus appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(435.5, 188, 40, 252) cornerRadius:20]];
        plusBox = CGRectMake(329.5, 188, 252, 252);
    } else {
        self.leftLayer.path = PlusLeftPath().CGPath;
        self.rightLayer.path = PlusRightPath().CGPath;
        self.centerLayer.path = PlusCenterPath().CGPath;
        plus = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(96.25, 64.519, 38.996, 7.471) cornerRadius:1.453];
        [plus appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(111.997, 48.76, 7.498, 38.997) cornerRadius:1.474]];
        plusBox = CGRectMake(96.25, 48.76, 38.996, 38.997);
    }
    // shape-слои не обрезаются по рамке, поэтому края остаются гладкими
    [self.artLayer addSublayer:self.leftLayer];
    [self.artLayer addSublayer:self.rightLayer];
    [self.artLayer addSublayer:self.centerLayer];
    // рамка плюсика с запасом, чтобы его края тоже не срезались
    [self setupLayer:self.iconLayer path:plus clip:CGRectInset(plusBox, -2, -2)];
}

- (void)settingsChanged {
    // в таббаре переустанавливаем кнопку целиком, в меню просто перекрашиваем
    if (self.superview && IsTikTokPlusButton(self.superview)) {
        SetupCustomPlusOnButton(self.superview);
    } else {
        [self applyCurrentStyling];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;

    CGSize art = self.artLayer.bounds.size;
    CGFloat maxWidth = self.secondDesign ? 47.0 : 43.0;
    CGFloat scale = MIN(maxWidth / art.width, MAX(h, 31.0) / art.height);
    self.artLayer.transform = CATransform3DMakeScale(scale, scale, 1.0);
    self.artLayer.position = CGPointMake((w - art.width * scale) / 2.0, (h - art.height * scale) / 2.0);

    [self applyCurrentStyling];
}

- (void)applyCurrentStyling {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    BOOL enabled = ([ud objectForKey:kPlusCustomEnabledKey] == nil) ? YES : [ud boolForKey:kPlusCustomEnabledKey];
    self.hidden = !enabled;
    if (!enabled) return;

    if (self.secondDesign != [ud boolForKey:kPlusStyle2Key]) {
        [self buildArt];
        [self setNeedsLayout];
    }
    UIColor *centerColor = ColorFromHex(GetSavedHex(PlusKey(kPlusCenterColorKey), @"#FFFFFF")) ?: [UIColor whiteColor];
    UIColor *leftColor   = ColorFromHex(GetSavedHex(PlusKey(kPlusLeftColorKey), @"#20D5EC")) ?: ColorFromHex(@"#20D5EC");
    UIColor *rightColor  = ColorFromHex(GetSavedHex(PlusKey(kPlusRightColorKey), @"#FA2D6C")) ?: ColorFromHex(@"#FA2D6C");
    UIColor *iconColor   = ColorFromHex(GetSavedHex(PlusKey(kPlusIconColorKey), @"#161823")) ?: [UIColor blackColor];

    [self.leftLayer cc_setFillColor:leftColor.CGColor];
    [self.rightLayer cc_setFillColor:rightColor.CGColor];
    [self.centerLayer cc_setFillColor:centerColor.CGColor];

    // градиент только на самом плюсике
    if (![ud boolForKey:PlusKey(kPlusGradEnabledKey)]) {
        self.iconLayer.colors = nil;
        self.iconLayer.backgroundColor = iconColor.CGColor;
        return;
    }

    UIColor *c1 = ColorFromHex(GetSavedHex(PlusKey(kPlusGradColor1Key), @"#8BE9FF")) ?: [UIColor cyanColor];
    UIColor *c2 = ColorFromHex(GetSavedHex(PlusKey(kPlusGradColor2Key), @"#FFFFFF")) ?: [UIColor systemPinkColor];
    UIColor *c3 = ColorFromHex(GetSavedHex(PlusKey(kPlusGradColor3Key), @"#FFA3C4")) ?: [UIColor systemPinkColor];
    NSInteger angle = [ud integerForKey:PlusKey(kPlusGradAngleKey)];
    CGFloat blur = ([ud objectForKey:PlusKey(kPlusGradBlurKey)] == nil) ? 0.5 : [ud floatForKey:PlusKey(kPlusGradBlurKey)];
    CGFloat halfSpread = 0.06 + (blur * 0.44);

    self.iconLayer.backgroundColor = c1.CGColor;
    self.iconLayer.colors = @[(__bridge id)c1.CGColor, (__bridge id)c2.CGColor, (__bridge id)c3.CGColor];
    self.iconLayer.locations = @[@(0.5 - halfSpread), @0.5, @(0.5 + halfSpread)];
    self.iconLayer.startPoint = (angle == 0) ? CGPointMake(0.0, 0.5) : (angle == 1) ? CGPointMake(0.5, 0.0) : CGPointMake(0.0, 0.0);
    self.iconLayer.endPoint   = (angle == 0) ? CGPointMake(1.0, 0.5) : (angle == 1) ? CGPointMake(0.5, 1.0) : CGPointMake(1.0, 1.0);
}

@end

static BOOL IsTikTokPlusButton(UIView *view) {
    if (!view || IsInsideCustomSheet(view)) return NO;
    NSString *clsName = NSStringFromClass([view class]);
    if ([clsName containsString:@"TabBarPlusButton"] ||
        [clsName containsString:@"FeedTabBarPlus"] ||
        [clsName isEqualToString:@"AWETabBarPlusButton"]) {
        return YES;
    }
    return NO;
}

static void SetupCustomPlusOnButton(UIView *btnView) {
    if (!btnView) return;
    // если кнопка вложена в другую такую же, рисуем только на внешней, иначе они прячут друг друга
    for (UIView *parent = btnView.superview; parent; parent = parent.superview) {
        if (IsTikTokPlusButton(parent)) return;
    }

    CustomTikTokPlusOverlay *overlay = nil;
    for (UIView *sub in btnView.subviews) {
        if ([sub isKindOfClass:[CustomTikTokPlusOverlay class]]) overlay = (CustomTikTokPlusOverlay *)sub;
    }
    BOOL enabled = ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusCustomEnabledKey] == nil)
        ? YES
        : [[NSUserDefaults standardUserDefaults] boolForKey:kPlusCustomEnabledKey];

    if ([btnView isKindOfClass:[UIButton class]]) {
        ((UIButton *)btnView).imageView.alpha = enabled ? 0.0 : 1.0;
    }
    if (!overlay) {
        overlay = [[CustomTikTokPlusOverlay alloc] initWithFrame:btnView.bounds];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [btnView addSubview:overlay];
    }
    for (UIView *sub in btnView.subviews) {
        if (sub != overlay) sub.alpha = enabled ? 0.0 : 1.0;
    }
    if (btnView.subviews.lastObject != overlay) [btnView bringSubviewToFront:overlay];
    overlay.alpha = 1.0;
    overlay.frame = btnView.bounds;
    [overlay applyCurrentStyling];

    if ([btnView isKindOfClass:[UIControl class]] && !objc_getAssociatedObject(btnView, "PlusAnimAttached")) {
        UIControl *ctrl = (UIControl *)btnView;
        [ctrl addTarget:ctrl action:@selector(cc_plusTouchDown) forControlEvents:UIControlEventTouchDown];
        [ctrl addTarget:ctrl action:@selector(cc_plusTouchUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        objc_setAssociatedObject(btnView, "PlusAnimAttached", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

#pragma mark - Обновление всей иерархии окон

static void RefreshLayerHierarchy(CALayer *layer) {
    if (!layer || [layer.name isEqualToString:kModLayerName]) return;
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
    if (!view || IsInsideCustomSheet(view) || IsStreakCountView(view)) return;

    if (IsTikTokPlusButton(view)) {
        SetupCustomPlusOnButton(view);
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

#pragma mark - Единое меню настроек в стиле TikTokModCloud (вертикальный список + живой предпросмотр)

typedef NS_ENUM(NSInteger, ColorTargetType) {
    ColorTargetAccent = 0,
    ColorTargetPlusCenter,
    ColorTargetPlusBrackets,
    ColorTargetPlusIcon,
    ColorTargetGrad1,
    ColorTargetGrad2,
    ColorTargetPlusRight,
    ColorTargetGrad3
};

@interface AccentColorSheetViewController : UIViewController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UIScrollView *mainScroll;
@property (nonatomic, assign) ColorTargetType activeColorTarget;

@property (nonatomic, strong) CustomTikTokPlusOverlay *livePlusPreview;
@property (nonatomic, strong) UISwitch *plusEnableSwitch;
@property (nonatomic, strong) UISwitch *gradEnableSwitch;
@property (nonatomic, strong) UISegmentedControl *angleSegment;
@property (nonatomic, strong) UISlider *blurSlider;
@property (nonatomic, strong) UILabel *blurValueLabel;

@property (nonatomic, strong) NSMutableDictionary<NSNumber *, UILabel *> *rowHexLabels;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, UIView *> *rowColorDots;
@property (nonatomic, strong) NSMutableArray<UIButton *> *presetButtons;
@property (nonatomic, strong) UIScrollView *accentRow;
@property (nonatomic, assign) BOOL addingAccentPreset;
@property (nonatomic, strong) UILabel *previewSubscribe;
@property (nonatomic, strong) UIImageView *previewHeart;
@property (nonatomic, copy) void (^onSettingsChanged)(void);
@end

@implementation AccentColorSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.tag = 778899;
    self.view.layer.name = kModLayerName;
    self.view.backgroundColor = [UIColor colorWithWhite:0.11 alpha:1.0];
    self.rowHexLabels = [NSMutableDictionary dictionary];
    self.rowColorDots = [NSMutableDictionary dictionary];

    CGFloat width = self.view.bounds.size.width;
    if (width <= 0) width = [UIScreen mainScreen].bounds.size.width;
    CGFloat pad = 16.0;

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((width - 36) / 2.0, 10, 36, 4)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.30 alpha:1.0];
    grabber.layer.cornerRadius = 2.0;
    [self.view addSubview:grabber];

    self.mainScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 22, width, self.view.bounds.size.height - 22)];
    self.mainScroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.mainScroll.showsVerticalScrollIndicator = YES;
    [self.view addSubview:self.mainScroll];

    CGFloat y = 10.0;
    CGFloat cardW = width - pad * 2;

    UILabel *modName = [[UILabel alloc] initWithFrame:CGRectMake(pad, y - 4, cardW, 36)];
    modName.text = @"SuperBitterMod";
    modName.textColor = [UIColor whiteColor];
    modName.font = [UIFont systemFontOfSize:30 weight:UIFontWeightHeavy];
    [self.mainScroll addSubview:modName];
    y += 44.0;

    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cardW - 168, 32)];
    header.text = @"Акцентный цвет";
    header.textColor = [UIColor whiteColor];
    header.font = [UIFont boldSystemFontOfSize:22];
    header.adjustsFontSizeToFitWidth = YES;
    [self.mainScroll addSubview:header];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(width - pad - 70, y + 2, 70, 28);
    [closeBtn setTitle:@"Готово" forState:UIControlStateNormal];
    [closeBtn setTitleColor:ColorFromHex(@"#00B0FF") forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [closeBtn addTarget:self action:@selector(dismissSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.mainScroll addSubview:closeBtn];
    y += 42.0;

    self.presetButtons = [NSMutableArray array];
    // HEX акцентного цвета стоит в шапке, левее «Готово»
    [self addHexButtonWithFrame:CGRectMake(width - pad - 160, y - 40, 84, 28) target:ColorTargetAccent];
    self.accentRow = [[UIScrollView alloc] initWithFrame:CGRectMake(0, y, width, 64)];
    self.accentRow.showsHorizontalScrollIndicator = NO;
    [self.mainScroll addSubview:self.accentRow];
    [self reloadAccentRow];
    y += 76.0;

    UILabel *desc = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cardW, 42)];
    desc.text = @"Заменяет розовый акцент TikTok в лайках, кнопках и вкладках. Обычные иконки и огоньки остаются без изменений.";
    desc.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    desc.font = [UIFont systemFontOfSize:13.5];
    desc.numberOfLines = 0;
    [self.mainScroll addSubview:desc];
    y += 48.0;

    UIView *accPreview = [self createCardAtY:y width:cardW height:86];
    [self.mainScroll addSubview:accPreview];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, 200, 18)];
    hint.text = @"Предпросмотр в интерфейсе";
    hint.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    hint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [accPreview addSubview:hint];

    self.previewSubscribe = [[UILabel alloc] initWithFrame:CGRectMake(16, 36, 134, 36)];
    self.previewSubscribe.text = @"Подписаться";
    self.previewSubscribe.textColor = [UIColor whiteColor];
    self.previewSubscribe.font = [UIFont boldSystemFontOfSize:14];
    self.previewSubscribe.textAlignment = NSTextAlignmentCenter;
    self.previewSubscribe.layer.cornerRadius = 8.0;
    self.previewSubscribe.clipsToBounds = YES;
    [accPreview addSubview:self.previewSubscribe];

    self.previewHeart = [[UIImageView alloc] initWithFrame:CGRectMake(cardW - 54, 34, 38, 38)];
    self.previewHeart.contentMode = UIViewContentModeScaleAspectFit;
    self.previewHeart.image = [UIImage systemImageNamed:@"heart.fill"];
    [accPreview addSubview:self.previewHeart];
    y += 100.0;

    // --- КНОПКА ПЛЮС, в том же стиле ---
    UILabel *plusTitle = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cardW, 28)];
    plusTitle.text = @"Кнопка Плюс";
    plusTitle.textColor = [UIColor whiteColor];
    plusTitle.font = [UIFont boldSystemFontOfSize:26];
    [self.mainScroll addSubview:plusTitle];
    y += 38.0;

    BOOL plusOn = ([[NSUserDefaults standardUserDefaults] objectForKey:kPlusCustomEnabledKey] == nil) ? YES : [[NSUserDefaults standardUserDefaults] boolForKey:kPlusCustomEnabledKey];
    self.plusEnableSwitch = [self addSwitchRowToCard:self.mainScroll atY:y title:@"Кастомная кнопка" isOn:plusOn action:@selector(togglePlusEnabled:)];
    y += 46.0;
    [self addSwitchRowToCard:self.mainScroll atY:y title:@"Второй дизайн" isOn:[[NSUserDefaults standardUserDefaults] boolForKey:kPlusStyle2Key] action:@selector(toggleStyle2:)];
    y += 46.0;

    UIView *previewCard = [self createCardAtY:y width:cardW height:86];
    [self.mainScroll addSubview:previewCard];
    UILabel *prevHint = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, 220, 18)];
    prevHint.text = @"Предпросмотр кнопки";
    prevHint.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    prevHint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [previewCard addSubview:prevHint];

    UIButton *tap = [UIButton buttonWithType:UIButtonTypeCustom];
    tap.frame = CGRectMake((cardW - 46) / 2.0, 40, 46, 30);
    [tap addTarget:self action:@selector(animatePreviewPressDown:) forControlEvents:UIControlEventTouchDown];
    [tap addTarget:self action:@selector(animatePreviewPressUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [previewCard addSubview:tap];
    self.livePlusPreview = [[CustomTikTokPlusOverlay alloc] initWithFrame:tap.bounds];
    [tap addSubview:self.livePlusPreview];
    y += 102.0;

    y = [self addColorRowAtY:y title:@"Центр кнопки" target:ColorTargetPlusCenter];
    y = [self addColorRowAtY:y title:@"Левая скобка" target:ColorTargetPlusBrackets];
    y = [self addColorRowAtY:y title:@"Правая скобка" target:ColorTargetPlusRight];
    y = [self addColorRowAtY:y title:@"Цвет плюсика" target:ColorTargetPlusIcon];

    BOOL gradOn = [[NSUserDefaults standardUserDefaults] boolForKey:PlusKey(kPlusGradEnabledKey)];
    self.gradEnableSwitch = [self addSwitchRowToCard:self.mainScroll atY:y title:@"Градиент на плюсике" isOn:gradOn action:@selector(toggleGradEnabled:)];
    y += 50.0;

    y = [self addColorRowAtY:y title:@"Градиент: цвет 1" target:ColorTargetGrad1];
    y = [self addColorRowAtY:y title:@"Градиент: цвет 2" target:ColorTargetGrad2];
    y = [self addColorRowAtY:y title:@"Градиент: цвет 3" target:ColorTargetGrad3];
    y += 4.0;

    self.angleSegment = [[UISegmentedControl alloc] initWithItems:@[@"Горизонталь", @"Вертикаль", @"Диагональ"]];
    self.angleSegment.frame = CGRectMake(pad, y, cardW, 32);
    self.angleSegment.selectedSegmentIndex = [[NSUserDefaults standardUserDefaults] integerForKey:PlusKey(kPlusGradAngleKey)];
    self.angleSegment.selectedSegmentTintColor = ColorFromHex(@"#00B0FF");
    [self.angleSegment setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateNormal];
    [self.angleSegment addTarget:self action:@selector(angleChanged:) forControlEvents:UIControlEventValueChanged];
    [self.mainScroll addSubview:self.angleSegment];
    y += 48.0;

    CGFloat savedBlur = ([[NSUserDefaults standardUserDefaults] objectForKey:PlusKey(kPlusGradBlurKey)] == nil) ? 0.5 : [[NSUserDefaults standardUserDefaults] floatForKey:PlusKey(kPlusGradBlurKey)];
    UILabel *blurTitle = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cardW - 70, 20)];
    blurTitle.text = @"Размытие стыка градиента";
    blurTitle.textColor = [UIColor whiteColor];
    blurTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [self.mainScroll addSubview:blurTitle];
    self.blurValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(width - pad - 60, y, 60, 20)];
    self.blurValueLabel.text = [NSString stringWithFormat:@"%ld%%", lroundf(savedBlur * 100)];
    self.blurValueLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.blurValueLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    self.blurValueLabel.textAlignment = NSTextAlignmentRight;
    [self.mainScroll addSubview:self.blurValueLabel];
    y += 26.0;

    self.blurSlider = [[UISlider alloc] initWithFrame:CGRectMake(pad, y, cardW, 30)];
    self.blurSlider.value = savedBlur;
    self.blurSlider.minimumTrackTintColor = ColorFromHex(@"#00B0FF");
    [self.blurSlider addTarget:self action:@selector(blurChanged:) forControlEvents:UIControlEventValueChanged];
    [self.mainScroll addSubview:self.blurSlider];
    y += 40.0;

    self.mainScroll.contentSize = CGSizeMake(width, y + 40.0);
    [self refreshAllUIValues];
}

// Кнопка с HEX-кодом, по нажатию — ручной ввод
- (void)addHexButtonWithFrame:(CGRect)frame target:(ColorTargetType)target {
    UIButton *hexBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    hexBtn.frame = frame;
    hexBtn.tag = target;
    [hexBtn addTarget:self action:@selector(promptHexForTarget:) forControlEvents:UIControlEventTouchUpInside];
    [self.mainScroll addSubview:hexBtn];

    UILabel *hexLbl = [[UILabel alloc] initWithFrame:hexBtn.bounds];
    hexLbl.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    hexLbl.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightSemibold];
    hexLbl.textAlignment = NSTextAlignmentRight;
    [hexBtn addSubview:hexLbl];
    self.rowHexLabels[@(target)] = hexLbl;
}

// Строка: слева название, справа HEX и кружок, открывающий палитру
- (CGFloat)addColorRowAtY:(CGFloat)y title:(NSString *)title target:(ColorTargetType)target {
    CGFloat width = self.mainScroll.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16, y, width - 184, 52)];
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont boldSystemFontOfSize:16];
    lbl.adjustsFontSizeToFitWidth = YES;
    [self.mainScroll addSubview:lbl];

    [self addHexButtonWithFrame:CGRectMake(width - 164, y, 84, 52) target:target];

    UIButton *circle = [UIButton buttonWithType:UIButtonTypeCustom];
    circle.frame = CGRectMake(width - 68, y, 52, 52);
    circle.layer.cornerRadius = 26.0;
    circle.tag = target;
    [circle addTarget:self action:@selector(openPaletteForTarget:) forControlEvents:UIControlEventTouchUpInside];
    [self.mainScroll addSubview:circle];
    self.rowColorDots[@(target)] = circle;
    return y + 64.0;
}

// Готовые цвета, затем #FE2C55, затем добавленные пользователем и кольцо «+»
- (void)reloadAccentRow {
    [self.accentRow.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [self.presetButtons removeAllObjects];

    NSMutableArray *hexes = [@[@"#33B5E5", @"#00D5FF", @"#866BF2", @"#E98BFF", @"#00C407", @"#FE2C55"] mutableCopy];
    [hexes addObjectsFromArray:[[NSUserDefaults standardUserDefaults] stringArrayForKey:kAccentUserPresetsKey] ?: @[]];

    UIButton *palette = [UIButton buttonWithType:UIButtonTypeSystem];
    palette.frame = CGRectMake(16, 6, 52, 52);
    palette.layer.cornerRadius = 15.0;
    palette.tag = ColorTargetAccent;
    [palette setImage:[UIImage systemImageNamed:@"paintpalette"] forState:UIControlStateNormal];
    [palette addTarget:self action:@selector(openPaletteForTarget:) forControlEvents:UIControlEventTouchUpInside];
    [self.accentRow addSubview:palette];
    self.rowColorDots[@(ColorTargetAccent)] = palette;

    CGFloat x = 82.0;
    for (NSString *hex in hexes) {
        UIButton *circle = [UIButton buttonWithType:UIButtonTypeCustom];
        circle.frame = CGRectMake(x, 6, 52, 52);
        circle.layer.cornerRadius = 26.0;
        circle.tag = ColorTargetAccent;
        circle.accessibilityIdentifier = hex;
        [circle addTarget:self action:@selector(selectPreset:) forControlEvents:UIControlEventTouchUpInside];
        [self.accentRow addSubview:circle];
        circle.layer.backgroundColor = ColorFromHex(hex).CGColor;
        [self.presetButtons addObject:circle];
        x += 66.0;
    }

    UIButton *add = [UIButton buttonWithType:UIButtonTypeCustom];
    add.frame = CGRectMake(x, 6, 52, 52);
    [add addTarget:self action:@selector(addAccentPreset) forControlEvents:UIControlEventTouchUpInside];
    [self.accentRow addSubview:add];

    CAGradientLayer *rainbow = [CAGradientLayer layer];
    rainbow.frame = add.bounds;
    rainbow.type = kCAGradientLayerConic;
    rainbow.startPoint = CGPointMake(0.5, 0.5);
    rainbow.endPoint = CGPointMake(0.5, 0.0);
    NSMutableArray *colors = [NSMutableArray array];
    for (NSString *hex in @[@"#FF3B30", @"#FFCC00", @"#34C759", @"#00C7FF", @"#3A5BFF", @"#B03CFF", @"#FF3B30"]) {
        [colors addObject:(__bridge id)ColorFromHex(hex).CGColor];
    }
    rainbow.colors = colors;
    CAShapeLayer *ring = [CAShapeLayer layer];
    ring.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(add.bounds, 2, 2)].CGPath;
    ring.fillColor = [UIColor clearColor].CGColor;
    ring.strokeColor = [UIColor blackColor].CGColor;
    ring.lineWidth = 3.5;
    rainbow.mask = ring;
    [add.layer addSublayer:rainbow];

    CAShapeLayer *plus = [CAShapeLayer layer];
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(17, 26)];
    [p addLineToPoint:CGPointMake(35, 26)];
    [p moveToPoint:CGPointMake(26, 17)];
    [p addLineToPoint:CGPointMake(26, 35)];
    plus.path = p.CGPath;
    plus.strokeColor = [UIColor colorWithWhite:0.65 alpha:1.0].CGColor;
    plus.lineWidth = 2.5;
    plus.lineCap = kCALineCapRound;
    [add.layer addSublayer:plus];

    self.accentRow.contentSize = CGSizeMake(x + 52.0 + 16.0, 64);
}

- (void)addAccentPreset {
    self.activeColorTarget = ColorTargetAccent;
    self.addingAccentPreset = YES;
    pickerIsOpen = YES;
    UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
    picker.selectedColor = GetCustomAccentColor();
    picker.supportsAlpha = NO;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

// Новый цвет попадает в ряд, когда палитру закрыли
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController API_AVAILABLE(ios(14.0)) {
    pickerIsOpen = NO;
    if (!self.addingAccentPreset) return;
    self.addingAccentPreset = NO;

    NSString *hex = HexFromColor(viewController.selectedColor);
    for (UIButton *b in self.presetButtons) {
        if ([b.accessibilityIdentifier isEqualToString:hex]) return;
    }
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSArray *saved = [ud stringArrayForKey:kAccentUserPresetsKey] ?: @[];
    [ud setObject:[saved arrayByAddingObject:hex] forKey:kAccentUserPresetsKey];
    [self reloadAccentRow];
    [self refreshAllUIValues];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.presentedViewController) pickerIsOpen = NO;
}

- (void)dismissSelf {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Построители элементов вертикального списка

- (UIView *)createCardAtY:(CGFloat)y width:(CGFloat)w height:(CGFloat)h {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16.0, y, w, h)];
    card.backgroundColor = [UIColor colorWithWhite:0.165 alpha:1.0];
    card.layer.cornerRadius = 16.0;
    return card;
}

- (void)addDividerToCard:(UIView *)card atY:(CGFloat)y {
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, y, card.bounds.size.width - 32, 0.5)];
    line.backgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
    [card addSubview:line];
}

- (UISwitch *)addSwitchRowToCard:(UIView *)card atY:(CGFloat)y title:(NSString *)title isOn:(BOOL)isOn action:(SEL)action {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16, y + 6, card.bounds.size.width - 90, 24)];
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont boldSystemFontOfSize:16];
    [card addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(card.bounds.size.width - 67, y + 3, 51, 31)];
    sw.on = isOn;
    sw.onTintColor = ColorFromHex(@"#00B0FF");
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [card addSubview:sw];
    return sw;
}

- (void)addColorRowToCard:(UIView *)card atY:(CGFloat)y title:(NSString *)title subtitle:(NSString *)subtitle target:(ColorTargetType)target {
    CGFloat w = card.bounds.size.width;

    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, y, w, 58)];
    [card addSubview:row];

    UIButton *paletteBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    paletteBtn.frame = CGRectMake(16, 11, 36, 36);
    paletteBtn.layer.cornerRadius = 18.0;
    paletteBtn.layer.borderWidth = 2.0;
    paletteBtn.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:1.0].CGColor;
    paletteBtn.tag = target;
    [paletteBtn addTarget:self action:@selector(openPaletteForTarget:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:paletteBtn];
    self.rowColorDots[@(target)] = paletteBtn;

    UILabel *tLbl = [[UILabel alloc] initWithFrame:CGRectMake(62, 10, w - 165, 20)];
    tLbl.text = title;
    tLbl.textColor = [UIColor whiteColor];
    tLbl.font = [UIFont boldSystemFontOfSize:15.5];
    [row addSubview:tLbl];

    UILabel *sLbl = [[UILabel alloc] initWithFrame:CGRectMake(62, 31, w - 165, 16)];
    sLbl.text = subtitle;
    sLbl.textColor = [UIColor colorWithWhite:0.50 alpha:1.0];
    sLbl.font = [UIFont systemFontOfSize:12];
    [row addSubview:sLbl];

    UIButton *hexBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    hexBtn.frame = CGRectMake(w - 98, 14, 82, 30);
    hexBtn.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    hexBtn.layer.cornerRadius = 8.0;
    hexBtn.tag = target;
    [hexBtn addTarget:self action:@selector(promptHexForTarget:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:hexBtn];

    UILabel *hexLbl = [[UILabel alloc] initWithFrame:hexBtn.bounds];
    hexLbl.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    hexLbl.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
    hexLbl.textAlignment = NSTextAlignmentCenter;
    [hexBtn addSubview:hexLbl];
    self.rowHexLabels[@(target)] = hexLbl;
}

#pragma mark - Логика обновления значений и предпросмотра

- (NSString *)hexForTarget:(ColorTargetType)target {
    switch (target) {
        case ColorTargetAccent:       return GetSavedHex(kAccentColorHexKey, @"#00B0FF");
        case ColorTargetPlusCenter:   return GetSavedHex(PlusKey(kPlusCenterColorKey), @"#FFFFFF");
        case ColorTargetPlusBrackets: return GetSavedHex(PlusKey(kPlusLeftColorKey), @"#20D5EC");
        case ColorTargetPlusRight:    return GetSavedHex(PlusKey(kPlusRightColorKey), @"#FA2D6C");
        case ColorTargetPlusIcon:     return GetSavedHex(PlusKey(kPlusIconColorKey), @"#161823");
        case ColorTargetGrad1:        return GetSavedHex(PlusKey(kPlusGradColor1Key), @"#8BE9FF");
        case ColorTargetGrad2:        return GetSavedHex(PlusKey(kPlusGradColor2Key), @"#FFFFFF");
        case ColorTargetGrad3:        return GetSavedHex(PlusKey(kPlusGradColor3Key), @"#FFA3C4");
    }
}

- (void)saveColor:(UIColor *)color forTarget:(ColorTargetType)target {
    NSString *hex = HexFromColor(color);
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    switch (target) {
        case ColorTargetAccent:
            cachedAccentColor = color;
            [recoloredImageCache removeAllObjects];
            [ud setObject:hex forKey:kAccentColorHexKey];
            break;
        case ColorTargetPlusCenter:
            [ud setObject:hex forKey:PlusKey(kPlusCenterColorKey)];
            break;
        case ColorTargetPlusBrackets:
            [ud setObject:hex forKey:PlusKey(kPlusLeftColorKey)];
            break;
        case ColorTargetPlusRight:
            [ud setObject:hex forKey:PlusKey(kPlusRightColorKey)];
            break;
        case ColorTargetPlusIcon:
            [ud setObject:hex forKey:PlusKey(kPlusIconColorKey)];
            break;
        case ColorTargetGrad1:
            [ud setObject:hex forKey:PlusKey(kPlusGradColor1Key)];
            break;
        case ColorTargetGrad2:
            [ud setObject:hex forKey:PlusKey(kPlusGradColor2Key)];
            break;
        case ColorTargetGrad3:
            [ud setObject:hex forKey:PlusKey(kPlusGradColor3Key)];
            break;
    }
    [ud synchronize];
    [self refreshAllUIValues];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)refreshAllUIValues {
    NSArray *targets = @[@(ColorTargetAccent), @(ColorTargetPlusCenter), @(ColorTargetPlusBrackets), @(ColorTargetPlusIcon), @(ColorTargetGrad1), @(ColorTargetGrad2), @(ColorTargetPlusRight), @(ColorTargetGrad3)];
    for (NSNumber *tNum in targets) {
        ColorTargetType t = [tNum integerValue];
        NSString *hex = [self hexForTarget:t];
        UIColor *col = ColorFromHex(hex) ?: [UIColor whiteColor];
        self.rowHexLabels[tNum].text = hex;
        self.rowColorDots[tNum].layer.backgroundColor = col.CGColor;
        CGFloat r = 0, g = 0, bl = 0, al = 0;
        [col getRed:&r green:&g blue:&bl alpha:&al];
        // на светлом фоне значок палитры тёмный
        self.rowColorDots[tNum].tintColor = (0.3 * r + 0.6 * g + 0.1 * bl > 0.7) ? [UIColor blackColor] : [UIColor whiteColor];
    }
    UIColor *accent = GetCustomAccentColor();
    self.previewSubscribe.backgroundColor = accent;
    self.previewHeart.tintColor = accent;
    for (UIButton *b in self.presetButtons) {
        BOOL selected = [b.accessibilityIdentifier caseInsensitiveCompare:[self hexForTarget:(ColorTargetType)b.tag]] == NSOrderedSame;
        // тонкая обводка, чтобы тёмные кружки было видно на чёрном
        b.layer.borderWidth = selected ? 3.0 : 1.0;
        b.layer.borderColor = (selected ? [UIColor whiteColor] : [UIColor colorWithWhite:0.25 alpha:1.0]).CGColor;
    }
    [self.livePlusPreview applyCurrentStyling];
}

- (void)selectPreset:(UIButton *)sender {
    [self saveColor:ColorFromHex(sender.accessibilityIdentifier) forTarget:(ColorTargetType)sender.tag];
}

- (void)togglePlusEnabled:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPlusCustomEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self.livePlusPreview applyCurrentStyling];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)toggleStyle2:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPlusStyle2Key];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    self.gradEnableSwitch.on = [ud boolForKey:PlusKey(kPlusGradEnabledKey)];
    self.angleSegment.selectedSegmentIndex = [ud integerForKey:PlusKey(kPlusGradAngleKey)];
    CGFloat blur = ([ud objectForKey:PlusKey(kPlusGradBlurKey)] == nil) ? 0.5 : [ud floatForKey:PlusKey(kPlusGradBlurKey)];
    self.blurSlider.value = blur;
    self.blurValueLabel.text = [NSString stringWithFormat:@"%ld%%", lroundf(blur * 100)];
    [self refreshAllUIValues];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)toggleGradEnabled:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:PlusKey(kPlusGradEnabledKey)];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self.livePlusPreview applyCurrentStyling];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)angleChanged:(UISegmentedControl *)sender {
    [[NSUserDefaults standardUserDefaults] setInteger:sender.selectedSegmentIndex forKey:PlusKey(kPlusGradAngleKey)];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self.livePlusPreview applyCurrentStyling];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)blurChanged:(UISlider *)sender {
    self.blurValueLabel.text = [NSString stringWithFormat:@"%ld%%", lroundf(sender.value * 100)];
    [[NSUserDefaults standardUserDefaults] setFloat:sender.value forKey:PlusKey(kPlusGradBlurKey)];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self.livePlusPreview applyCurrentStyling];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)animatePreviewPressDown:(UIButton *)sender {
    [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        sender.transform = CGAffineTransformMakeScale(1.16, 1.16);
    } completion:nil];
}

- (void)animatePreviewPressUp:(UIButton *)sender {
    [UIView animateWithDuration:0.20 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.8 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        sender.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)openPaletteForTarget:(UIButton *)sender {
    self.activeColorTarget = (ColorTargetType)sender.tag;
    self.addingAccentPreset = NO;
    if (@available(iOS 14.0, *)) {
        UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
        picker.selectedColor = ColorFromHex([self hexForTarget:self.activeColorTarget]) ?: [UIColor whiteColor];
        picker.supportsAlpha = NO;
        picker.delegate = self;
        pickerIsOpen = YES;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController API_AVAILABLE(ios(14.0)) {
    [self saveColor:viewController.selectedColor forTarget:self.activeColorTarget];
}

- (void)promptHexForTarget:(UIButton *)sender {
    ColorTargetType target = (ColorTargetType)sender.tag;
    NSString *currentHex = [self hexForTarget:target];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Ввод HEX-кода"
                                                                   message:@"Введите 6-значный код цвета (например, #00B0FF)"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = currentHex;
        textField.placeholder = @"#00B0FF";
        textField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    }];

    [alert addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Применить" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *input = alert.textFields.firstObject.text;
        UIColor *parsed = ColorFromHex(input);
        if (parsed) {
            [self saveColor:parsed forTarget:target];
        }
    }]];

    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - Контроллер жеста и шторки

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
    [[NSNotificationCenter defaultCenter] postNotificationName:kPlusChangedNotification object:nil];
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
    sheetVC.onSettingsChanged = ^{
        [weakSelf refreshAllWindows];
    };

    if (@available(iOS 13.0, *)) {
        sheetVC.modalPresentationStyle = UIModalPresentationPageSheet;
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
    if (!pickerIsOpen && IsTikTokBrandPinkRGBA(red, green, blue, alpha)) {
        return [GetCustomAccentColor() colorWithAlphaComponent:alpha];
    }
    return [self cc_colorWithRed:red green:green blue:blue alpha:alpha];
}

+ (UIColor *)cc_colorWithDisplayP3Red:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha {
    if (!pickerIsOpen && IsTikTokBrandPinkRGBA(red, green, blue, alpha)) {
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

@implementation UIControl (CustomPlusAnimation)
- (void)cc_plusTouchDown {
    [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = CGAffineTransformMakeScale(1.16, 1.16);
    } completion:nil];
}

- (void)cc_plusTouchUp {
    [UIView animateWithDuration:0.20 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.8 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = CGAffineTransformIdentity;
    } completion:nil];
}
@end

@implementation UIView (CustomAccent)
- (void)cc_setBackgroundColor:(UIColor *)color {
    if (!IsInsideCustomSheet(self) && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setBackgroundColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setBackgroundColor:color];
}

- (void)cc_setTintColor:(UIColor *)color {
    if (!IsInsideCustomSheet(self) && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTintColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTintColor:color];
}

- (void)cc_layoutSubviews {
    [self cc_layoutSubviews];
    if (IsTikTokPlusButton(self)) {
        SetupCustomPlusOnButton(self);
    }
}

- (void)cc_didMoveToWindow {
    [self cc_didMoveToWindow];
    if (self.window && !IsInsideCustomSheet(self) && !IsStreakCountView(self)) {
        if (IsTikTokPlusButton(self)) {
            SetupCustomPlusOnButton(self);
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
    if (!IsInsideCustomSheet(self) && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
        [self cc_setTextColor:[GetCustomAccentColor() colorWithAlphaComponent:CGColorGetAlpha(color.CGColor)]];
        return;
    }
    [self cc_setTextColor:color];
}
@end

@implementation UIButton (CustomAccent)
- (void)cc_setTitleColor:(UIColor *)color forState:(UIControlState)state {
    if (!IsInsideCustomSheet(self) && !IsStreakCountView(self) && IsTikTokBrandPink(color)) {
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
    NSDictionary *design2 = @{
        kPlusCenterColorKey: @"#000000", kPlusLeftColorKey: @"#0BD5E8", kPlusRightColorKey: @"#FD2467",
        kPlusIconColorKey: @"#FFFFFF", kPlusGradEnabledKey: @YES, kPlusGradAngleKey: @2, kPlusGradBlurKey: @0.5,
        kPlusGradColor1Key: @"#A0E4F8", kPlusGradColor2Key: @"#D0B8F8", kPlusGradColor3Key: @"#E8A8E0"
    };
    NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
    for (NSString *key in design2) defaults[[key stringByAppendingString:@"_2"]] = design2[key];
    [[NSUserDefaults standardUserDefaults] registerDefaults:defaults];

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
