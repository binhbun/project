#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <stdlib.h>
#import <stdint.h>
#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import <dlfcn.h>
#import "fishhook.h"
#import <sys/stat.h>
#import <fcntl.h>
#import <stdarg.h>

#import <malloc/malloc.h>
#define RO_FONT_COUNT 6
static NSString * const kROFontKey = @"RO_Font";
// 0 = font hệ thống. Tên section phải khớp với LDFLAGS.
static const char *kROFontSect[RO_FONT_COUNT]  = { NULL, "__ro_bevn", "__ro_hand", "__ro_mine", "__ro_pacifico", "__ro_vt323" };
// Cân lại cỡ chữ vì mỗi font rộng/hẹp khác nhau
static const CGFloat kROFontScale[RO_FONT_COUNT] = { 1.0, 0.95, 1.10, 0.80, 0.85, 1.20 };

static NSInteger ROFontIndex(void) {
    NSInteger i = [[NSUserDefaults standardUserDefaults] integerForKey:kROFontKey];
    return (i >= 0 && i < RO_FONT_COUNT) ? i : 0;
}

static id ROFontDescriptor(NSInteger i) {
    static id cache[RO_FONT_COUNT];
    if (i <= 0 || i >= RO_FONT_COUNT) return nil;
    if (cache[i]) return cache[i];
    Dl_info info;
    if (!dladdr((const void *)&ROFontIndex, &info)) return nil;
    unsigned long size = 0;
    uint8_t *bytes = getsectiondata((const struct mach_header_64 *)info.dli_fbase, "__TEXT", kROFontSect[i], &size);
    if (!bytes || !size) { NSLog(@"[RobloxOptimizer] Thiếu font %s", kROFontSect[i]); return nil; }
    NSData *data = [NSData dataWithBytesNoCopy:bytes length:size freeWhenDone:NO];
    cache[i] = CFBridgingRelease(CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data));
    return cache[i];
}

// sys = font hệ thống gốc, dùng khi chọn "Hệ thống" hoặc font lỗi
static UIFont *ROFontFrom(UIFont *sys) {
    NSInteger i = ROFontIndex();
    id desc = ROFontDescriptor(i);
    if (!desc) return sys;
    return (UIFont *)CFBridgingRelease(CTFontCreateWithFontDescriptor(
        (__bridge CTFontDescriptorRef)desc, sys.pointSize * kROFontScale[i], NULL));
}
static UIFont *ROFont(CGFloat size, UIFontWeight weight) {
    return ROFontFrom([UIFont systemFontOfSize:size weight:weight]);
}

// Đổi font cho label, nút, ô nhập trong cả cây view
static void ROApplyFonts(UIView *v) {
    static const void *kOrig = &kOrig;
    if (!v || [v isKindOfClass:[UISegmentedControl class]] || [v isKindOfClass:[UISwitch class]]) return;
    UILabel *label = nil;
    if ([v isKindOfClass:[UILabel class]]) label = (UILabel *)v;
    else if ([v isKindOfClass:[UIButton class]]) label = ((UIButton *)v).titleLabel;
    UITextField *field = [v isKindOfClass:[UITextField class]] ? (UITextField *)v : nil;
    UIFont *current = label ? label.font : field.font;
    if (current) {
        UIFont *orig = objc_getAssociatedObject(v, kOrig);
        if (!orig) {
            orig = current;
            objc_setAssociatedObject(v, kOrig, orig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        label.font = ROFontFrom(orig);
        field.font = ROFontFrom(orig);
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.7;
    }
    if ([v isKindOfClass:[UIButton class]] || field) return;
    for (UIView *sub in v.subviews) ROApplyFonts(sub);
}

@interface ROFontPicker : UISegmentedControl
@property (nonatomic, copy) void (^onChange)(void);
@end
@implementation ROFontPicker
- (instancetype)init {
    self = [super initWithItems:@[@"Mặc Định", @"Be VN", @"Patrick Hand", @"Pixel (Minecraft)", @"Pacifico", @"Retro"]];
    if (self) {
        self.apportionsSegmentWidthsByContent = YES;
        self.selectedSegmentIndex = ROFontIndex();
        self.backgroundColor = [UIColor colorWithRed:0.14 green:0.18 blue:0.28 alpha:1.0];
        if (@available(iOS 13.0, *))
            self.selectedSegmentTintColor = [UIColor colorWithRed:0.22 green:0.52 blue:1.0 alpha:1.0];
        [self addTarget:self action:@selector(picked) forControlEvents:UIControlEventValueChanged];
        [self refresh];
    }
    return self;
}
- (void)refresh {
    NSDictionary *attr = @{ NSForegroundColorAttributeName: [UIColor whiteColor],
                            NSFontAttributeName: ROFont(12, UIFontWeightMedium) };
    [self setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self setTitleTextAttributes:attr forState:UIControlStateSelected];
}
- (void)picked {
    [[NSUserDefaults standardUserDefaults] setInteger:self.selectedSegmentIndex forKey:kROFontKey];
    [self refresh];
    if (self.onChange) self.onChange();
}
@end



static char ROGameFontPath[1024];
static int (*ROOrigOpen)(const char *, int, ...);
static FILE *(*ROOrigFopen)(const char *, const char *);
static int (*ROOrigStat)(const char *, struct stat *);

static const char *ROFontRedirect(const char *p) {
    if (!p || !strstr(p, "/content/fonts/")) return p;
    const char *ext = strrchr(p, '.');
    if (!ext || (strcasecmp(ext, ".ttf") && strcasecmp(ext, ".otf"))) return p;
    const char *name = strrchr(p, '/') + 1;
    if (strcasestr(name, "emoji") || strcasestr(name, "icon") || strcasestr(name, "cjk")) return p;
    return ROGameFontPath;
}
static int ROOpen(const char *p, int flags, ...) {
    int mode = 0;
    if (flags & O_CREAT) { va_list a; va_start(a, flags); mode = va_arg(a, int); va_end(a); }
    if ((flags & O_ACCMODE) == O_RDONLY) p = ROFontRedirect(p);
    return ROOrigOpen(p, flags, mode);
}
static FILE *ROFopen(const char *p, const char *m) {
    if (m && m[0] == 'r' && !strchr(m, '+')) p = ROFontRedirect(p);
    return ROOrigFopen(p, m);
}
static int ROStat(const char *p, struct stat *s) { return ROOrigStat(ROFontRedirect(p), s); }

static void ROInstallGameFontHook(void) {
    NSInteger i = ROFontIndex();
    if (i == 0) return;
    Dl_info info;
    if (!dladdr((const void *)&ROFontIndex, &info)) return;
    unsigned long size = 0;
    uint8_t *bytes = getsectiondata((const struct mach_header_64 *)info.dli_fbase, "__TEXT", kROFontSect[i], &size);
    if (!bytes || !size) return;
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ro_gamefont.ttf"];
    if (![[NSData dataWithBytes:bytes length:size] writeToFile:path atomically:YES]) return;
    strlcpy(ROGameFontPath, path.fileSystemRepresentation, sizeof(ROGameFontPath));
    struct rebinding r[] = {
        {"open",  (void *)ROOpen,  (void **)&ROOrigOpen},
        {"fopen", (void *)ROFopen, (void **)&ROOrigFopen},
        {"stat",  (void *)ROStat,  (void **)&ROOrigStat},
    };
    rebind_symbols(r, 3);
}

NS_ASSUME_NONNULL_BEGIN

#define RO_XOR_KEY 0x5A

static inline NSString * _Nullable ROXorDecode(const uint8_t *bytes, size_t len, uint8_t baseKey) {
    if (!bytes || len == 0) return nil;
    char *out = (char *)malloc(len + 1);
    if (!out) return nil;
    for (size_t i = 0; i < len; i++) {
        out[i] = (char)(bytes[i] ^ (uint8_t)((baseKey + i) & 0xFF));
    }
    out[len] = '\0';
    NSString *s = [[NSString alloc] initWithBytesNoCopy:out
                                                 length:len
                                               encoding:NSUTF8StringEncoding
                                           freeWhenDone:YES];
    if (!s) free(out);
    return s;
}

#define RO_XOR_DECODE(arr, key) ROXorDecode((const uint8_t *)(arr), sizeof(arr), (uint8_t)(key))
#define RO_STR(name)            RO_XOR_DECODE(kROXor_##name, RO_XOR_KEY)

static CGFloat RORealScale = 0.0;        
static UILabel *ROHudLabel = nil;

static CGFloat ROTrueScale(void) {
    return RORealScale > 0 ? RORealScale : [UIScreen mainScreen].scale;
}

@interface ROSharpHudLabel : UILabel
@end
@implementation ROSharpHudLabel
- (void)setContentScaleFactor:(CGFloat)f {
    (void)f;
    [super setContentScaleFactor:ROTrueScale()];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    self.contentScaleFactor = ROTrueScale();
    [self setNeedsDisplay];
}
@end

static void ROFindGameView(UIView *v, UIView * __strong *best, CGFloat *bestArea) {
    if (v.hidden) return;
    if ([v.layer isKindOfClass:[CAMetalLayer class]]) {
        CGFloat area = v.bounds.size.width * v.bounds.size.height;
        if (area > *bestArea) { *bestArea = area; *best = v; }
    }
    for (UIView *sub in v.subviews) ROFindGameView(sub, best, bestArea);
}

static void ROLayoutHud(void) {
    UILabel *hud = ROHudLabel;
    UIView *host = hud.superview;
    if (!host) return;

    UIView *game = nil;
    CGFloat area = 0;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w != host) ROFindGameView(w, &game, &area);
        }
    }

    UIView *ref = game ?: host;
    CGFloat h = 20.0;
    CGFloat width = MIN(320.0, ref.bounds.size.width - 20.0);
    if (width <= 0) return;

    CGFloat x = CGRectGetMidX(ref.bounds);
    CGFloat y = CGRectGetMinY(ref.bounds) + ref.safeAreaInsets.top + 2.0 + h / 2.0;
    CGPoint c = [ref convertPoint:CGPointMake(x, y) toView:host];
    CGPoint right = [ref convertPoint:CGPointMake(x + 100.0, y) toView:host];

    hud.bounds = CGRectMake(0, 0, width, h);
    hud.center = c;
    hud.transform = CGAffineTransformMakeRotation(atan2(right.y - c.y, right.x - c.x));
}

static void RORainbow(UILabel *label) {
    __weak UILabel *weakLabel = label;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
        UILabel *l = weakLabel;
        if (!l) { [t invalidate]; return; }
        l.textColor = [UIColor colorWithHue:fmod(CACurrentMediaTime() * 0.3, 1.0) saturation:0.8 brightness:1.0 alpha:1.0];
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}

static void ROAttachHud(UIWindow *host) {
    if (ROHudLabel || !host) return;

    UILabel *hud = [[ROSharpHudLabel alloc] init];
    hud.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    hud.adjustsFontSizeToFitWidth = YES;
    hud.minimumScaleFactor = 0.7;
    hud.textColor = [UIColor whiteColor];
    hud.backgroundColor = [UIColor clearColor];
    hud.shadowColor = [UIColor colorWithWhite:0 alpha:0.8];
    hud.shadowOffset = CGSizeMake(1, 1);
    hud.textAlignment = NSTextAlignmentCenter;
    hud.layer.cornerRadius = 8;
    hud.clipsToBounds = YES;
    hud.userInteractionEnabled = NO;       
    hud.layer.zPosition = 10000;         
    hud.text = @"FPS: --";
    [host addSubview:hud];
    ROHudLabel = hud;
    ROApplyFonts(hud);
    RORainbow(hud);

    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        (void)t;
        ROLayoutHud();
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    ROLayoutHud();
}


static const uint8_t kROXor_TITLE[]        = {0x0A,0x08,0x1E,0x7D,0x19,0x1E,0x2D,0x28,0x2C,0x24};
static const uint8_t kROXor_RESET[]        = {0x11,0x33,0x9F,0xE9,0x37,0x7F,0x10,0x09,0x83,0xD8,0xC1,0x06,0x46,0x0A,0x89,0xD3,0xDD,0x08,0x4C,0xA9,0xFF,0x8E,0xCB,0xFA,0x1C,0x1B};
static const uint8_t kROXor_S_LIGHT[]      = {0x09,0x32,0x9F,0xF7,0x2B,0x7F,0x0E,0x09,0x83,0xD9,0xDD};
static const uint8_t kROXor_S_BAL[]        = {0x17,0xBA,0xE6,0xEA,0x3D,0x7F,0xA4,0xF0,0x83,0xD8,0xEF,0x0B,0x0E};
static const uint8_t kROXor_S_MAN[]        = {0x0E,0x98,0xE5,0x24,0x7E,0x3C,0x08,0x80,0xD9,0xEA,0x0A,0x0D};
static const uint8_t kROXor_SCALE_LBL[]    = {0x9E,0xCB,0xBD,0xE6,0xC7,0x7F,0x10,0x09,0xA1,0xC1,0x0A,0x45,0x01,0x0E,0x89,0xD3,0xC9,0x02,0x56};
static const uint8_t kROXor_FPS_LBL[]      = {0x1C,0x0B,0x0F,0x7D,0x33,0xBE,0xDB,0xC4,0x01,0x43,0x10,0x0C,0xA5,0xCD,0x1D,0x53};
static const uint8_t kROXor_TEX_LBL[]      = {0x1D,0x32,0xBD,0xE7,0xFD,0x32,0x40,0x15,0x07,0x1B,0x10,0x10,0x14,0x02,0x48,0x41,0x09,0x03,0x8D,0xD6,0xFF,0x01,0x17,0x51,0x04,0xB7,0xF7,0x1B,0x11,0x5E,0x42};
static const uint8_t kROXor_SHD_LBL[]      = {0x0E,0xBA,0xE6,0xF2,0x2A,0x7F,0xA4,0xF0,0x83,0xD8,0xF1,0x45,0x04,0xA4,0xDB,0x07,0x0D,0x51};
static const uint8_t kROXor_FX_LBL[]       = {0x0E,0xBA,0xE6,0xF2,0x2A,0x7F,0x08,0x08,0x83,0xD8,0xE3,0x10,0x46,0x86,0xD3,0xC0,0x04,0x0C,0x56};
static const uint8_t kROXor_SIZE_LBL[]     = {0x0E,0x3E,0x24,0x29,0x2B,0x2D,0x05,0x41,0x16,0x82,0xDF,0xF4,0x0F,0x47,0xAC,0xF8,0x0B,0x51};
static const uint8_t kROXor_SAVE_EXIT[]    = {0x16,0x9D,0xEC,0x28,0x7E,0x79,0x40,0x35,0x0A,0x0C,0xA7,0xC4,0x12};
static const uint8_t kROXor_CLOSE[]        = {0x9E,0xCB,0x9F,0xEE,0x30,0x38,0x40,0x0C,0x07,0x0D,0x11};
static const uint8_t kROXor_HINT[]         = {0x0E,0x3A,0x2C,0x7D,0x6D,0x7F,0x0E,0x06,0xA1,0xD0,0x0A,0x45,0x54,0x47,0xAC,0xF8,0x8B,0xD0,0xEF,0x4D,0x8F,0xD5,0xD9,0x1F,0x5D,0x1B,0x1D,0x94,0xCD,0xF0,0x16,0x59,0x13,0x18,0x13,0x13,0x5E,0x09,0x43,0x21,0xA2,0xEE,0xE1,0xEB,0xF3};
static const uint8_t kROXor_DISCORD[]      = {0x1E,0x32,0x2F,0x3E,0x31,0x2D,0x04};
static const uint8_t kROXor_OK[]           = {0x15,0x10};
static const uint8_t kROXor_DONE[]         = {0x02,0x34,0x32,0x3A};
static const uint8_t kROXor_ERR_TITLE[]    = {0x9E,0xCB,0xBD,0xE6,0xC7,0x7F,0x10,0x09,0xA1,0xC1,0x0A,0x45,0x01,0x0E,0x89,0xD3,0xC9,0x02,0x4C,0x06,0x06,0xAC,0xC4,0x1F,0x15,0x53,0x1C,0x94,0xCD,0xD4,0x08,0x59,0x16,0x9A,0xC7,0xFA};
static const uint8_t kROXor_ERR_MSG[]      = {0x0E,0xBA,0xE7,0xD4,0x7E,0x33,0x81,0xDA,0xE5,0x43,0x14,0x0D,0x87,0xDD,0xCB,0x00,0x4A,0x1F,0x8D,0xD6,0xC5,0x4F,0x40,0x5F,0x43,0x43,0x54,0xB1,0xE7,0x96,0xC2,0xC6,0x14,0x5B,0x4D,0x53,0x4E,0x4F,0xA0,0xA9,0xF4,0x40,0x29,0xA5,0xE2,0x66,0x33,0x2C,0xAA,0xBB,0xA2,0xBE,0xBE,0xAF,0xF8,0xFE,0x73,0x29,0x23,0xF6,0xB6,0xA7,0xB6,0xAE,0xAF,0xB2,0xB2};
static const uint8_t kROXor_SAVED_T[]      = {0x9E,0xCB,0x9F,0xFE,0x7E,0x33,0xA6,0xD1,0x17,0x43,0x07,0xA6,0xC6,0x0E,0x48,0xAD,0xFB,0x8A,0xD6,0xDA,0x1A};
static const uint8_t kROXor_SAVED_M[]      = {0x19,0xBA,0xE6,0xFA,0x30,0x7F,0x14,0x09,0x0D,0xA0,0xC5,0x11,0x46,0x00,0x09,0x04,0x0F,0x4B,0xA8,0xFC,0x8F,0xD4,0xF3,0x51,0xB1,0xD2,0x04,0x55,0x12,0x96,0xC3,0xDC,0x14,0x1C,0x5C,0x1E,0xBD,0xDF,0xE9,0xA1,0x46,0x12,0x65,0x3F,0x31,0xF3,0xA6,0xA9,0xC2,0x48,0x2F,0xF4,0xAE,0xE2,0x71,0x2A,0x0D,0xB3,0xF8,0x74,0x2C,0x36,0xF1,0xB9,0xFD,0xFA,0xF1,0xF8,0xBE,0xEC,0xC1,0xD4,0x82,0x67,0x35,0x66,0x15,0x89};
static const uint8_t kROXor_QUIT_NOW[]     = {0x0E,0x33,0x33,0x9E,0xFF,0x2B,0x40,0x0F,0x05,0x02,0x1D};
static const uint8_t kROXor_LATER[]        = {0x9E,0xCB,0xBD,0xE6,0xDD,0x7F,0x13,0x00,0x17};
static const uint8_t kROXor_SAFE_T[]       = {0x19,0x33,0xBD,0xE7,0xE1,0x7F,0xA4,0xF0,0x83,0xD8,0xFD,0x45,0x07,0x09,0x48,0x1D,0x05,0xA8,0xCC,0x03};
static const uint8_t kROXor_SAFE_M[]       = {0x1D,0x3A,0x31,0x38,0x7E,0x3D,0x81,0xDA,0xE9,0x43,0x12,0xA1,0xE5,0x09,0x0F,0x49,0x58,0x4B,0x00,0x8C,0xD4,0xC8,0x1E,0x51,0x1E,0x1A,0xB7,0xDF,0x18,0x57,0x0C,0x10,0x9B,0xC1,0xC3,0x0D,0x5E,0x11,0x43,0x2B,0xEC,0xA3,0x40,0x14,0x45,0x24,0xA8,0xEA,0xE2,0xFE,0xF5,0x6C,0x35,0x0C,0xFE,0xB1,0xE4,0x72,0x2F,0x14,0xB6,0xD4,0x5B,0x3B,0xF4,0xBB,0xFE,0x7C,0x24,0x2E,0xCE,0xC6,0x8C};
static const uint8_t kROXor_URL_DISCORD[]  = {0x32,0x2F,0x28,0x2D,0x2D,0x65,0x4F,0x4E,0x05,0x0E,0x12,0x08,0x09,0x05,0x09,0x47,0x09,0x04,0x01,0x42,0x0A,0x0B,0x5F};
static const uint8_t kROXor_URL_LOGO[]     = {0x32,0x2F,0x28,0x2D,0x2D,0x65,0x4F,0x4E,0x00,0x01,0x09,0x0E,0x12,0x14,0x46,0x0A,0x05,0x06,0x43,0x18,0x1E,0x03,0x1F,0x10,0x16,0x00,0x5B,0x1C,0x1B,0x10,0x27,0x4F,0x18,0x4A,0x4B,0x1B,0x4B,0x1D,0xE3,0xB8,0xE4,0xB2,0xE5,0xE7,0xBE,0xD8,0xBF,0xBD,0xBD,0xB3,0xB9,0xB4,0xBC,0xB9,0xBE,0xE1,0xFC,0xF4};
static const uint8_t kROXor_LOGO_FILE[]    = {0x2A,0x28,0x3E,0x02,0x32,0x30,0x07,0x0E,0x4C,0x13,0x0A,0x02};
static const uint8_t kROXor_FPS_FMT[]      = {0x0A,0x08,0x1E,0x7D,0x19,0x1E,0x2D,0x28,0x2C,0x24,0x44,0x19,0x46,0x42,0x46,0x59,0x0C,0x4B,0x2A,0x3D,0x3D,0x4F,0xB2,0xC6,0x52,0x56,0x5A,0x45,0x10,0x57,0x35,0x3B,0x5A,0xB9,0xCB,0x5D,0x5B,0x3F};
static const uint8_t kROXor_MODE_POT[]     = {0x09,0x32,0x9F,0xF7,0x2B,0x7F,0x0E,0x09,0x83,0xD9,0xDD};
static const uint8_t kROXor_MODE_BAL[]     = {0x17,0xBA,0xE6,0xEA,0x3D,0x7F,0xA4,0xF0,0x83,0xD8,0xEF,0x0B,0x0E};
static const uint8_t kROXor_MODE_MAN[]     = {0x0E,0x33,0xBD,0xE6,0xF9,0x7F,0x03,0xA2,0xD6,0x0D,0x03};
static const uint8_t kROXor_FLAGS_JSON[]   = {0x19,0x37,0x35,0x38,0x30,0x2B,0x21,0x11,0x12,0x30,0x01,0x11,0x12,0x0E,0x06,0x0E,0x19,0x45,0x06,0x1E,0x01,0x01};
static const uint8_t kROXor_CFG_DIR[]      = {0x19,0x37,0x35,0x38,0x30,0x2B,0x33,0x04,0x16,0x17,0x0D,0x0B,0x01,0x14};

// ============================================================
// CONFIG
// ============================================================

typedef NS_ENUM(NSInteger, ROPresetMode) {
    ROPresetModePotato = 0,
    ROPresetModeBalanced = 1,
    ROPresetModeManual = 2
};

@interface ROConfig : NSObject
@property (atomic, assign) ROPresetMode presetMode;
@property (atomic, assign) CGFloat resolutionScale;
@property (atomic, assign) BOOL textureClampingEnabled;
@property (atomic, assign) NSUInteger maxTextureDimension;
@property (atomic, assign) BOOL disableShadows;
@property (atomic, assign) BOOL disablePostFX;
@property (atomic, assign) NSInteger targetFPS;
+ (instancetype)sharedConfig;
- (void)applyPreset:(ROPresetMode)mode;
- (void)save;
- (void)load;
@end

static NSString * const kROConfigInitializedKey        = @"RO_ConfigInitialized";
static NSString * const kROConfigPresetModeKey         = @"RO_PresetMode";
static NSString * const kROConfigResolutionScaleKey    = @"RO_ResolutionScale";
static NSString * const kROConfigTextureClampingKey    = @"RO_TextureClamping";
static NSString * const kROConfigMaxTextureDimensionKey= @"RO_MaxTextureDimension";
static NSString * const kROConfigDisableShadowsKey     = @"RO_DisableShadows";
static NSString * const kROConfigDisablePostFXKey      = @"RO_DisablePostFX";
static NSString * const kROConfigTargetFPSKey          = @"RO_TargetFPS";

@implementation ROConfig
+ (instancetype)sharedConfig {
    static ROConfig *s = nil; static dispatch_once_t t;
    dispatch_once(&t, ^{ s = [[ROConfig alloc] init]; });
    return s;
}
- (instancetype)init { self = [super init]; if (self) [self load]; return self; }

- (void)applyPreset:(ROPresetMode)mode {
    @synchronized(self) {
        _presetMode = mode;
        switch (mode) {
            case ROPresetModePotato:
                _resolutionScale = 0.10f; _textureClampingEnabled = YES; _maxTextureDimension = 4;
                _disableShadows = YES; _disablePostFX = YES; _targetFPS = 30; break;
            case ROPresetModeBalanced:
                _resolutionScale = 1.0f; _textureClampingEnabled = NO; _maxTextureDimension = 512;
                _disableShadows = NO; _disablePostFX = NO; _targetFPS = 0; break;
            case ROPresetModeManual:
                if (_resolutionScale < 0.099 || _resolutionScale > 1.001) _resolutionScale = 1.0f;
                if (_maxTextureDimension == 0) _maxTextureDimension = 512;
                if (_targetFPS != 30 && _targetFPS != 60 && _targetFPS != 0) _targetFPS = 60;
                break;
        }
    }
}
- (void)load {
    @synchronized(self) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        if (![d boolForKey:kROConfigInitializedKey]) { [self applyPreset:ROPresetModeBalanced]; [self save]; return; }
        _presetMode = (ROPresetMode)[d integerForKey:kROConfigPresetModeKey];
        _resolutionScale = (CGFloat)[d doubleForKey:kROConfigResolutionScaleKey];
        _textureClampingEnabled = [d boolForKey:kROConfigTextureClampingKey];
        _maxTextureDimension = (NSUInteger)[d integerForKey:kROConfigMaxTextureDimensionKey];
        _disableShadows = [d boolForKey:kROConfigDisableShadowsKey];
        _disablePostFX = [d boolForKey:kROConfigDisablePostFXKey];
        _targetFPS = [d integerForKey:kROConfigTargetFPSKey];
        if (_presetMode == ROPresetModePotato || _presetMode == ROPresetModeBalanced) {
            [self applyPreset:_presetMode];
        } else {
            if (_resolutionScale < 0.099 || _resolutionScale > 1.001) _resolutionScale = 1.0f;
            if (_maxTextureDimension == 0) _maxTextureDimension = 512;
            if (_targetFPS != 30 && _targetFPS != 60 && _targetFPS != 0) _targetFPS = 60;
        }
    }
}
- (void)save {
    @synchronized(self) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setBool:YES forKey:kROConfigInitializedKey];
        [d setInteger:(NSInteger)_presetMode forKey:kROConfigPresetModeKey];
        [d setDouble:(double)_resolutionScale forKey:kROConfigResolutionScaleKey];
        [d setBool:_textureClampingEnabled forKey:kROConfigTextureClampingKey];
        [d setInteger:(NSInteger)_maxTextureDimension forKey:kROConfigMaxTextureDimensionKey];
        [d setBool:_disableShadows forKey:kROConfigDisableShadowsKey];
        [d setBool:_disablePostFX forKey:kROConfigDisablePostFXKey];
        [d setInteger:_targetFPS forKey:kROConfigTargetFPSKey];
        [d synchronize];
    }
}
@end

// ============================================================
// METAL HOOKS
// ============================================================

static const void *kROSkip = &kROSkip;
static inline NSUInteger ROSkip(id t) { return t ? [objc_getAssociatedObject(t, kROSkip) unsignedIntegerValue] : 0; }

static BOOL ROSwizzle(Class cls, SEL sel, id (^make)(IMP orig)) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    IMP orig = method_getImplementation(m);
    IMP repl = imp_implementationWithBlock(make(orig));
    if (!class_addMethod(cls, sel, repl, method_getTypeEncoding(m)))
        method_setImplementation(class_getInstanceMethod(cls, sel), repl);
    return YES;
}
static BOOL ROIsCompressed(MTLPixelFormat f) {
    NSUInteger v = (NSUInteger)f;
    return (v >= 130 && v <= 153) || (v >= 160 && v <= 167) || (v >= 170 && v <= 183) || (v >= 186 && v <= 218);
}
static NSUInteger ROLevelsToSkip(MTLTextureDescriptor *d) {
    ROConfig *c = [ROConfig sharedConfig];
    if (!c.textureClampingEnabled || !ROIsCompressed(d.pixelFormat)) return 0;
    if (d.usage & (MTLTextureUsageRenderTarget | MTLTextureUsageShaderWrite)) return 0;
    if (d.textureType != MTLTextureType2D && d.textureType != MTLTextureType2DArray && d.textureType != MTLTextureTypeCube) return 0;
    NSUInteger max = c.maxTextureDimension ?: 512, k = 0;
    while (k + 1 < d.mipmapLevelCount && (MAX(d.width, d.height) >> k) > max) k++;
    return k;
}

typedef void (*ROReplaceFull)(id, SEL, MTLRegion, NSUInteger, NSUInteger, const void *, NSUInteger, NSUInteger);
typedef void (*ROReplaceShort)(id, SEL, MTLRegion, NSUInteger, const void *, NSUInteger);
typedef id   (*ROView)(id, SEL, MTLPixelFormat, MTLTextureType, NSRange, NSRange);
typedef void (*ROBufTex)(id, SEL, id, NSUInteger, NSUInteger, NSUInteger, MTLSize, id, NSUInteger, NSUInteger, MTLOrigin);
typedef void (*ROBufTexOpt)(id, SEL, id, NSUInteger, NSUInteger, NSUInteger, MTLSize, id, NSUInteger, NSUInteger, MTLOrigin, MTLBlitOption);
typedef void (*ROTexTex)(id, SEL, id, NSUInteger, NSUInteger, MTLOrigin, MTLSize, id, NSUInteger, NSUInteger, MTLOrigin);
typedef void (*ROTexLevels)(id, SEL, id, NSUInteger, NSUInteger, id, NSUInteger, NSUInteger, NSUInteger, NSUInteger);
typedef void (*ROTexAll)(id, SEL, id, id);

static BOOL ROHookTextureClass(Class cls) {
    BOOL ok = ROSwizzle(cls, @selector(replaceRegion:mipmapLevel:slice:withBytes:bytesPerRow:bytesPerImage:), ^id(IMP o) {
        return ^(id t, MTLRegion r, NSUInteger l, NSUInteger s, const void *b, NSUInteger row, NSUInteger img) {
            NSUInteger k = ROSkip(t);
            if (l >= k) ((ROReplaceFull)o)(t, @selector(replaceRegion:mipmapLevel:slice:withBytes:bytesPerRow:bytesPerImage:), r, l - k, s, b, row, img);
        };
    });
    ok &= ROSwizzle(cls, @selector(replaceRegion:mipmapLevel:withBytes:bytesPerRow:), ^id(IMP o) {
        return ^(id t, MTLRegion r, NSUInteger l, const void *b, NSUInteger row) {
            NSUInteger k = ROSkip(t);
            if (l >= k) ((ROReplaceShort)o)(t, @selector(replaceRegion:mipmapLevel:withBytes:bytesPerRow:), r, l - k, b, row);
        };
    });
    ok &= ROSwizzle(cls, @selector(newTextureViewWithPixelFormat:textureType:levels:slices:), ^id(IMP o) {
        return ^id(id t, MTLPixelFormat f, MTLTextureType ty, NSRange lv, NSRange sl) NS_RETURNS_RETAINED {
            NSUInteger k = ROSkip(t);
            if (k) {
                NSUInteger end = NSMaxRange(lv) > k ? NSMaxRange(lv) - k : 1;
                lv.location = lv.location > k ? lv.location - k : 0;
                lv.length = MAX((NSUInteger)1, end - lv.location);
            }
            return ((ROView)o)(t, @selector(newTextureViewWithPixelFormat:textureType:levels:slices:), f, ty, lv, sl);
        };
    });
    return ok;
}
static BOOL ROHookBlitClass(Class cls) {
    SEL a = @selector(copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:);
    BOOL ok = ROSwizzle(cls, a, ^id(IMP o) {
        return ^(id e, id buf, NSUInteger off, NSUInteger row, NSUInteger img, MTLSize sz, id dst, NSUInteger s, NSUInteger l, MTLOrigin org) {
            NSUInteger k = ROSkip(dst);
            if (l >= k) ((ROBufTex)o)(e, a, buf, off, row, img, sz, dst, s, l - k, org);
        };
    });
    SEL b = @selector(copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:options:);
    ok &= ROSwizzle(cls, b, ^id(IMP o) {
        return ^(id e, id buf, NSUInteger off, NSUInteger row, NSUInteger img, MTLSize sz, id dst, NSUInteger s, NSUInteger l, MTLOrigin org, MTLBlitOption opt) {
            NSUInteger k = ROSkip(dst);
            if (l >= k) ((ROBufTexOpt)o)(e, b, buf, off, row, img, sz, dst, s, l - k, org, opt);
        };
    });
    SEL c = @selector(copyFromTexture:sourceSlice:sourceLevel:sourceOrigin:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:);
    ok &= ROSwizzle(cls, c, ^id(IMP o) {
        return ^(id e, id src, NSUInteger ss, NSUInteger sl, MTLOrigin so, MTLSize sz, id dst, NSUInteger ds, NSUInteger dl, MTLOrigin org) {
            NSUInteger ks = ROSkip(src), kd = ROSkip(dst);
            if (sl >= ks && dl >= kd) ((ROTexTex)o)(e, c, src, ss, sl - ks, so, sz, dst, ds, dl - kd, org);
        };
    });
    SEL d = @selector(copyFromTexture:sourceSlice:sourceLevel:toTexture:destinationSlice:destinationLevel:sliceCount:levelCount:);
    ok &= ROSwizzle(cls, d, ^id(IMP o) {
        return ^(id e, id src, NSUInteger ss, NSUInteger sl, id dst, NSUInteger ds, NSUInteger dl, NSUInteger sc, NSUInteger lc) {
            NSUInteger ks = ROSkip(src), kd = ROSkip(dst);
            NSUInteger cut = MAX(ks > sl ? ks - sl : 0, kd > dl ? kd - dl : 0);
            if (lc > cut) ((ROTexLevels)o)(e, d, src, ss, sl + cut - ks, dst, ds, dl + cut - kd, sc, lc - cut);
        };
    });
    SEL w = @selector(copyFromTexture:toTexture:);
    ok &= ROSwizzle(cls, w, ^id(IMP o) {
        return ^(id<MTLBlitCommandEncoder> e, id<MTLTexture> src, id<MTLTexture> dst) {
            NSUInteger ks = ROSkip(src), kd = ROSkip(dst);
            if (ks == kd) { ((ROTexAll)o)(e, w, src, dst); return; }
            NSUInteger total = MIN(src.mipmapLevelCount + ks, dst.mipmapLevelCount + kd), first = MAX(ks, kd);
            NSUInteger slices = src.arrayLength * (src.textureType == MTLTextureTypeCube ? 6 : 1);
            for (NSUInteger s = 0; s < slices; s++)
                for (NSUInteger l = first; l < total; l++)
                    [e copyFromTexture:src sourceSlice:s sourceLevel:l toTexture:dst destinationSlice:s destinationLevel:l sliceCount:1 levelCount:1];
        };
    });
    return ok;
}
static void ROInstallMetalHooks(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) return;
        MTLTextureDescriptor *pd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:4 height:4 mipmapped:NO];
        id<MTLTexture> probe = [device newTextureWithDescriptor:pd];
        id<MTLCommandBuffer> cb = [[device newCommandQueue] commandBuffer];
        id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
        BOOL ready = probe && blit && ROHookTextureClass([probe class]) && ROHookBlitClass([blit class]);
        [blit endEncoding];
        if (!ready) { NSLog(@"[RobloxOptimizer] Texture clamping unavailable."); return; }
        SEL sel = @selector(newTextureWithDescriptor:);
        ROSwizzle([device class], sel, ^id(IMP o) {
            return ^id(id dev, MTLTextureDescriptor *desc) NS_RETURNS_RETAINED {
                typedef id (*Fn)(id, SEL, MTLTextureDescriptor *);
                NSUInteger k = desc ? ROLevelsToSkip(desc) : 0;
                if (!k) return ((Fn)o)(dev, sel, desc);
                MTLTextureDescriptor *small = [desc copy];
                small.width = MAX((NSUInteger)1, desc.width >> k);
                small.height = MAX((NSUInteger)1, desc.height >> k);
                small.mipmapLevelCount = desc.mipmapLevelCount - k;
                id tex = ((Fn)o)(dev, sel, small);
                if (!tex) return ((Fn)o)(dev, sel, desc);
                objc_setAssociatedObject(tex, kROSkip, @(k), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return tex;
            };
        });
    });
}

// ============================================================
// RESOLUTION HOOKS
// ============================================================

static CGFloat ROLaunchScale = 1.0;

static void ROScaleMetalViews(UIView *view) {
    if ([view.layer isKindOfClass:[CAMetalLayer class]]) {
        CGFloat want = RORealScale * ROLaunchScale;
        if (fabs(view.contentScaleFactor - want) > 0.001) {
            view.contentScaleFactor = want;
            [view setNeedsLayout];
        }
    }
    for (UIView *sub in view.subviews) ROScaleMetalViews(sub);
}
static void ROHookScreenGetter(SEL sel) {
    Method m = class_getInstanceMethod([UIScreen class], sel);
    if (!m) return;
    CGFloat (*orig)(id, SEL) = (CGFloat (*)(id, SEL))method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^CGFloat(UIScreen *screen) {
        CGFloat v = orig(screen, sel);
        return screen == [UIScreen mainScreen] ? v * ROLaunchScale : v;
    }));
}
static void ROInstallResolutionHooks(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{
        CGFloat k = [ROConfig sharedConfig].resolutionScale;
        if (k < 0.099 || k > 1.001 || fabs(k - 1.0) <= 0.001) return;
        RORealScale = [UIScreen mainScreen].scale;
        ROLaunchScale = k;
        ROHookScreenGetter(@selector(scale));
        ROHookScreenGetter(@selector(nativeScale));
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
                for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
                    if (![scene isKindOfClass:[UIWindowScene class]]) continue;
                    for (UIWindow *w in ((UIWindowScene *)scene).windows) ROScaleMetalViews(w);
                }
            }];
            [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
        });
    });
}

static int ROCapFPS = 0;

static void ROUpdateCap(void) {
    NSInteger fps = [ROConfig sharedConfig].targetFPS;
    NSProcessInfo *p = [NSProcessInfo processInfo];
    if (fps >= 0 && [[NSUserDefaults standardUserDefaults] boolForKey:@"RO_Thermal"] && (p.thermalState >= NSProcessInfoThermalStateSerious || p.lowPowerModeEnabled)) ;
    __atomic_store_n(&ROCapFPS, (int)fps, __ATOMIC_RELAXED);
}

static void ROInstallPacing(void) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    id<MTLCommandBuffer> probe = [[dev newCommandQueue] commandBuffer];
    if (!probe) return;
    ROSwizzle([probe class], @selector(presentDrawable:), ^id(IMP o) {
        return ^(id<MTLCommandBuffer> cb, id<MTLDrawable> d) {
            int fps = __atomic_load_n(&ROCapFPS, __ATOMIC_RELAXED);
            if (fps > 0) [cb presentDrawable:d afterMinimumDuration:1.0 / fps];
            else ((void (*)(id, SEL, id))o)(cb, @selector(presentDrawable:), d);
        };
    });
}

static void ROInstallSmoothing(void) {
    if ([ROConfig sharedConfig].presetMode == ROPresetModeBalanced) return; // Mặc định: giữ game gốc
    ROUpdateCap();
    ROInstallPacing();
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *name in @[NSProcessInfoThermalStateDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification]) {
        [nc addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { ROUpdateCap(); }];
    }
    
}

// ============================================================
// FAST FLAGS
// ============================================================

@interface ROFastFlags : NSObject
+ (NSDictionary<NSString *, id> *)currentFlagsDictionary;
+ (BOOL)writeFastFlagsConfigurationWithError:(NSError * _Nullable * _Nullable)error;
+ (NSString *)bundleSettingsPath;
+ (NSString *)documentsSettingsPath;
+ (NSString *)applicationSupportSettingsPath;
@end

@implementation ROFastFlags
+ (NSDictionary<NSString *, id> *)currentFlagsDictionary {
    ROConfig *config = [ROConfig sharedConfig];
    NSMutableDictionary<NSString *, id> *flags = [NSMutableDictionary dictionary];
    flags[@"FIntRenderShadowIntensity"] = config.disableShadows ? @(0) : @(1);
    flags[@"FFlagDebugDisableDeferredShading"] = @YES;
    flags[@"DFFlagDisablePostFx"] = config.disablePostFX ? @YES : @NO;
    flags[@"FIntFRMQualityLevelOverride"] = @(1);
    flags[@"FFlagGlobalWindActive"] = @NO;
    flags[@"DFIntTaskSchedulerTargetFps"] = @(config.targetFPS);
    if (config.disableShadows) flags[@"DFFlagDebugPauseVoxelizer"] = @YES;
    flags[@"DFIntDebugFRMQualityLevelOverride"] = @(1);
    if (config.textureClampingEnabled) {
        flags[@"DFFlagTextureQualityOverrideEnabled"] = @YES;
        flags[@"DFIntTextureQualityOverride"] = @(config.maxTextureDimension <= 256 ? 0 : 1);
    }
    if (config.presetMode == ROPresetModePotato) {
        flags[@"FFlagDebugSkyGray"] = @YES;
        flags[@"FIntFRMMinGrassDistance"] = @0;
        flags[@"FIntFRMMaxGrassDistance"] = @0;
        flags[@"FIntGrassMovementReducedMotionFactor"] = @0;
        flags[@"FIntDebugForceMSAASamples"] = @1;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistance"] = @75;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistanceL12"] = @100;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistanceL23"] = @125;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistanceL34"] = @150;
    }
    return [flags copy];
}
+ (NSString *)bundleSettingsPath {
    return [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@/%@", RO_STR(CFG_DIR), RO_STR(FLAGS_JSON)]];
}
+ (NSString *)documentsSettingsPath {
    NSArray *p = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *d = p.firstObject ?: NSTemporaryDirectory();
    return [d stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@/%@", RO_STR(CFG_DIR), RO_STR(FLAGS_JSON)]];
}
+ (NSString *)applicationSupportSettingsPath {
    NSArray *p = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *d = p.firstObject ?: NSTemporaryDirectory();
    return [d stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@/%@", RO_STR(CFG_DIR), RO_STR(FLAGS_JSON)]];
}
+ (BOOL)writeFastFlagsConfigurationWithError:(NSError * _Nullable * _Nullable)error {
    if ([ROConfig sharedConfig].presetMode == ROPresetModeBalanced) {
        for (NSString *p in @[[self bundleSettingsPath], [self documentsSettingsPath], [self applicationSupportSettingsPath]])
            [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
        return YES;
    }

    NSDictionary *flags = [self currentFlagsDictionary];
    NSError *jsonError = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:flags options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!jsonData) { if (error) *error = jsonError; return NO; }
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL okAny = NO; NSError *last = nil;
    NSArray<NSString *> *targets = @[[self bundleSettingsPath], [self documentsSettingsPath], [self applicationSupportSettingsPath]];
    for (NSString *p in targets) {
        NSString *dir = [p stringByDeletingLastPathComponent];
        if (![fm fileExistsAtPath:dir]) [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSError *w = nil;
        if ([jsonData writeToFile:p options:NSDataWritingAtomic error:&w]) okAny = YES; else last = w;
    }
    if (!okAny && error) *error = last;
    return okAny;
}
@end

// ============================================================
// FLOATING BUTTON
// ============================================================

@interface ROFloatingButton : UIView
@property (nonatomic, copy, nullable) void (^tapHandler)(void);
- (instancetype)initWithFrame:(CGRect)frame;
@end

@interface ROFloatingButton ()
@property (nonatomic, strong) UIPanGestureRecognizer *panGesture;
@property (nonatomic, strong) UITapGestureRecognizer *tapGesture;
@property (nonatomic, strong) UILabel *iconLabel;
@property (nonatomic, assign) BOOL isDragging;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactLight;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactMedium;
@end

@implementation ROFloatingButton
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; if (self) [self setupUI]; return self; }
- (void)setupUI {
    self.backgroundColor = [UIColor clearColor];
    self.layer.cornerRadius = self.bounds.size.width / 2.0;
    self.layer.masksToBounds = NO;
    self.layer.borderColor = [UIColor colorWithRed:0.35 green:0.62 blue:0.98 alpha:0.90].CGColor;
    self.layer.borderWidth = 1.5;
    self.layer.shadowColor = [UIColor colorWithRed:0.20 green:0.55 blue:1.0 alpha:0.50].CGColor;
    self.layer.shadowOpacity = 0.60;
    self.layer.shadowOffset = CGSizeMake(0, 4);
    self.layer.shadowRadius = 10.0;

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:blur];
    bv.frame = self.bounds;
    bv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bv.layer.cornerRadius = self.bounds.size.width / 2.0;
    bv.layer.masksToBounds = YES;
    bv.userInteractionEnabled = NO;
    [self addSubview:bv];

    UIView *tint = [[UIView alloc] initWithFrame:self.bounds];
    tint.backgroundColor = [UIColor colorWithRed:0.10 green:0.14 blue:0.22 alpha:0.48];
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tint.layer.cornerRadius = self.bounds.size.width / 2.0;
    tint.layer.masksToBounds = YES;
    tint.userInteractionEnabled = NO;
    [bv.contentView addSubview:tint];

    self.iconLabel = [[UILabel alloc] initWithFrame:self.bounds];
    self.iconLabel.text = @"⚡";
    self.iconLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    self.iconLabel.textAlignment = NSTextAlignmentCenter;
    self.iconLabel.textColor = [UIColor whiteColor];
    self.iconLabel.userInteractionEnabled = NO;
    [self addSubview:self.iconLabel];
    [self loadLogo];

    if (@available(iOS 10.0, *)) {
        if ([UIImpactFeedbackGenerator class]) {
            self.impactLight = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            self.impactMedium = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        }
    }
    self.panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [self addGestureRecognizer:self.panGesture];
    self.tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [self.tapGesture requireGestureRecognizerToFail:self.panGesture];
    [self addGestureRecognizer:self.tapGesture];
}
- (void)loadLogo {
    NSString *path = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:RO_STR(LOGO_FILE)];
    UIImageView *logo = [[UIImageView alloc] initWithFrame:self.bounds];
    logo.contentMode = UIViewContentModeScaleAspectFill;
    logo.layer.cornerRadius = self.bounds.size.width / 2.0;
    logo.clipsToBounds = YES;
    [self addSubview:logo];
    __weak typeof(self) weakSelf = self;
    void (^show)(UIImage *) = ^(UIImage *img) { logo.image = img; weakSelf.iconLabel.hidden = YES; };
    UIImage *cached = [UIImage imageWithContentsOfFile:path];
    if (cached) { show(cached); return; }
    NSURL *url = [NSURL URLWithString:RO_STR(URL_LOGO)];
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        if (err || ![res isKindOfClass:[NSHTTPURLResponse class]] || ((NSHTTPURLResponse *)res).statusCode != 200) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [data writeToFile:path atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{ show(img); });
    }] resume];
}
- (void)handleTap:(UITapGestureRecognizer *)g {
    (void)g;
    if (self.isDragging) return;
    if (@available(iOS 10.0, *)) {
        if (self.impactMedium) [self.impactMedium impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) {
            UIImpactFeedbackGenerator *f = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
            [f prepare]; [f impactOccurred];
        }
    }
    if (self.tapHandler) self.tapHandler();
}
- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *sv = self.superview; if (!sv) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.isDragging = YES;
        if (@available(iOS 10.0, *)) {
            if (self.impactLight) [self.impactLight impactOccurred];
            else if ([UIImpactFeedbackGenerator class]) {
                UIImpactFeedbackGenerator *f = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [f prepare]; [f impactOccurred];
            }
        }
        [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.transform = CGAffineTransformMakeScale(1.10, 1.10);
        } completion:nil];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:sv];
        self.center = CGPointMake(self.center.x + t.x, self.center.y + t.y);
        [pan setTranslation:CGPointZero inView:sv];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.transform = CGAffineTransformIdentity;
        } completion:nil];
        UIEdgeInsets in = UIEdgeInsetsZero;
        if (@available(iOS 11.0, *)) in = sv.safeAreaInsets;
        CGFloat r = self.bounds.size.width / 2.0;
        CGFloat minX = in.left + r + 10.0, maxX = sv.bounds.size.width - in.right - r - 10.0;
        CGFloat minY = in.top + r + 10.0, maxY = sv.bounds.size.height - in.bottom - r - 10.0;
        CGFloat tx = (self.center.x < sv.bounds.size.width / 2.0) ? minX : maxX;
        CGFloat ty = MIN(MAX(self.center.y, minY), maxY);
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.center = CGPointMake(tx, ty);
        } completion:^(BOOL f) {
            (void)f;
            self.isDragging = NO;
            if (@available(iOS 10.0, *)) {
                if (self.impactLight) [self.impactLight impactOccurred];
                else if ([UIImpactFeedbackGenerator class]) {
                    UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                    [fb impactOccurred];
                }
            }
        }];
    }
}
@end

static BOOL ROOverlayHidden = NO;

static BOOL ROPref(NSString *k) { return [[NSUserDefaults standardUserDefaults] boolForKey:k]; }

static double ROUsedMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / 1048576.0;
}

static void ROLightClean(void) {
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    malloc_zone_pressure_relief(NULL, 0);
}

@interface ROMemButton : UIView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, assign) BOOL busy;
- (void)tick;
@end

@implementation ROMemButton
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.10 green:0.14 blue:0.22 alpha:0.85];
        self.layer.cornerRadius = frame.size.width / 2.0;
        self.layer.borderWidth = 1.5;
        self.layer.borderColor = [UIColor colorWithRed:0.35 green:0.62 blue:0.98 alpha:0.9].CGColor;
        _label = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, 3, 3)];
        _label.numberOfLines = 2;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.textColor = [UIColor whiteColor];
        _label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        _label.adjustsFontSizeToFitWidth = YES;
        [self addSubview:_label];
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(clean)]];
        [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    }
    return self;
}
- (void)tick {
    if (!self.hidden && !self.busy) self.label.text = [NSString stringWithFormat:@"▤ RAM\n%.0f MB", ROUsedMB()];
}
- (void)drag:(UIPanGestureRecognizer *)p {
    UIView *sv = self.superview;
    if (!sv) return;
    CGPoint t = [p translationInView:sv];
    CGFloat r = self.bounds.size.width / 2.0;
    self.center = CGPointMake(MIN(MAX(self.center.x + t.x, r), sv.bounds.size.width - r),
                              MIN(MAX(self.center.y + t.y, r), sv.bounds.size.height - r));
    [p setTranslation:CGPointZero inView:sv];
}
- (void)clean {
    if (self.busy) return;
    self.busy = YES;
    double before = ROUsedMB();
    self.label.text = @"Đang\ndọn...";
    ROLightClean();
    // Báo "thiếu RAM" để game tự bỏ cache của nó
    UIApplication *app = [UIApplication sharedApplication];
    SEL warn = NSSelectorFromString(@"_performMemoryWarning");
    if ([app respondsToSelector:warn]) ((void (*)(id, SEL))[app methodForSelector:warn])(app, warn);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self.label.text = [NSString stringWithFormat:@"Đã giải\n%.0f MB", MAX(0.0, before - ROUsedMB())];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ self.busy = NO; });
    });
}
@end

static ROMemButton *ROMemView = nil;

static void ROSyncRAMButton(UIView * _Nullable host) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            if (ROPref(@"RO_AutoClean")) ROLightClean();
        }];
    });
    if (!ROMemView && host && ROPref(@"RO_RamBtn")) {
        ROMemView = [[ROMemButton alloc] initWithFrame:CGRectMake(20, 170, 58, 58)];
        [host addSubview:ROMemView];
        NSTimer *t = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *x) { [ROMemView tick]; }];
        [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
    }
    ROMemView.hidden = ROOverlayHidden || !ROPref(@"RO_RamBtn");
    [ROMemView tick];
}
// ============================================================
// MENU VIEW CONTROLLER
// ============================================================

static void ROMarkCleanExit(void);

@interface ROMenuViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onDismiss)(void);
@property (nonatomic, strong) UIView *dialogCard;
@property (nonatomic, strong) UITextField *scaleTextField;
@property (nonatomic, strong) UISlider *scaleSlider;
@property (nonatomic, strong) UISegmentedControl *presetControl;
@property (nonatomic, strong) UISegmentedControl *fpsControl;
@property (nonatomic, strong) UISegmentedControl *textureSizeControl;
@property (nonatomic, strong) UISwitch *textureClampingSwitch;
@property (nonatomic, strong) UISwitch *shadowsSwitch;
@property (nonatomic, strong) UISwitch *postFxSwitch;
@property (nonatomic, assign, readonly) BOOL isDismissing;
- (void)presentInParent:(UIViewController *)parent;
- (void)dismissMenu;
@end

@interface ROMenuViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIView *subControlsContainer;
@property (nonatomic, strong) UIButton *saveExitButton;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *discordButton;
@property (nonatomic, strong) UISelectionFeedbackGenerator *selectionFeedback;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactLight;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactMedium;
@property (nonatomic, assign, readwrite) BOOL isDismissing;
@end

@implementation ROMenuViewController
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
- (BOOL)prefersStatusBarHidden { return NO; }

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> c) {
        (void)c;
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.dialogCard.transform = CGAffineTransformIdentity;
            self.dialogCard.transform = [self cardTransform];
        });
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> c) {
        (void)c;
        self.dialogCard.transform = CGAffineTransformIdentity;
        self.dialogCard.transform = [self cardTransform];
    }];
}

- (CGAffineTransform)cardTransform {
    CGSize v = self.view.bounds.size;
    UIEdgeInsets in = self.view.safeAreaInsets;

    BOOL turn = v.height > v.width;

    CGFloat availW = (turn ? v.height : v.width)  - in.left - in.right  - 24.0;
    CGFloat availH = (turn ? v.width  : v.height) - in.top  - in.bottom - 16.0;
    if (availW <= 0 || availH <= 0) return CGAffineTransformIdentity;

    static const CGFloat kCardW = 750.0;
    static const CGFloat kCardH = 550.0;
    CGFloat k = MIN((CGFloat)1.0, MIN(availW / kCardW, availH / kCardH));

    CGAffineTransform t = CGAffineTransformMakeScale(k, k);
    if (turn) t = CGAffineTransformRotate(t, M_PI_2);
    return t;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    self.dialogCard.transform = CGAffineTransformIdentity;
    self.dialogCard.transform = [self cardTransform];

    for (UIView *s in self.dialogCard.subviews) {
        if ([s isKindOfClass:[UIVisualEffectView class]]) {
            s.frame = self.dialogCard.bounds;
            break;
        }
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    [self setupViewHierarchy];
    [self loadConfigIntoUI];
    ROApplyFonts(self.dialogCard);
    if (@available(iOS 10.0, *)) {
        if ([UISelectionFeedbackGenerator class]) {
            self.selectionFeedback = [[UISelectionFeedbackGenerator alloc] init];
            [self.selectionFeedback prepare];
        }
        if ([UIImpactFeedbackGenerator class]) {
            self.impactLight  = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            self.impactMedium = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        }
    }
}

static UIImage *ROSegmentedTintImage(UIColor *color, CGSize size) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = NO;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height)
                                                    cornerRadius:6.0];
        [p fill];
    }];
}

- (void)setupViewHierarchy {
    self.view.backgroundColor = [UIColor clearColor];

    self.dialogCard = [[UIView alloc] init];
    self.dialogCard.backgroundColor = [UIColor colorWithRed:0.08 green:0.11 blue:0.17 alpha:0.75];
    self.dialogCard.layer.cornerRadius = 18.0;
    if (@available(iOS 13.0, *)) {
        if ([self.dialogCard.layer respondsToSelector:@selector(setCornerCurve:)])
            self.dialogCard.layer.cornerCurve = kCACornerCurveContinuous;
    }
    self.dialogCard.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    self.dialogCard.layer.borderWidth = 1.0;
    self.dialogCard.layer.shadowColor = [UIColor colorWithRed:0.15 green:0.45 blue:0.95 alpha:0.40].CGColor;
    self.dialogCard.layer.shadowOffset = CGSizeMake(0, 8);
    self.dialogCard.layer.shadowRadius = 24.0;
    self.dialogCard.layer.shadowOpacity = 0.60;
    self.dialogCard.layer.masksToBounds = NO;
    self.dialogCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.dialogCard];

    UIVisualEffectView *cardBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    cardBlur.frame = self.dialogCard.bounds;
    cardBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cardBlur.layer.cornerRadius = 18.0;
    cardBlur.layer.masksToBounds = YES;
    if (@available(iOS 13.0, *)) {
        if ([cardBlur.layer respondsToSelector:@selector(setCornerCurve:)])
            cardBlur.layer.cornerCurve = kCACornerCurveContinuous;
    }
    cardBlur.userInteractionEnabled = NO;
    [self.dialogCard addSubview:cardBlur];

    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.scrollView.showsHorizontalScrollIndicator = NO;
    [self.dialogCard addSubview:self.scrollView];

    self.contentView = [[UIView alloc] init];
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentView];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = RO_STR(TITLE);
    titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:titleLabel];

    UIButton *resetButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [resetButton setTitle:RO_STR(RESET) forState:UIControlStateNormal];
    resetButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [resetButton addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    resetButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:resetButton];
    [NSLayoutConstraint activateConstraints:@[
        [resetButton.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor],
        [resetButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16]
    ]];

    UIColor *segSelectedTint = [UIColor colorWithRed:0.22 green:0.52 blue:1.0 alpha:1.0];
    UIColor *segNormalTint   = [UIColor colorWithRed:0.14 green:0.18 blue:0.28 alpha:1.0];
    UIImage *selImg   = ROSegmentedTintImage(segSelectedTint, CGSizeMake(1, 1));
    UIImage *normImg  = ROSegmentedTintImage(segNormalTint,   CGSizeMake(1, 1));

    NSDictionary *attr = @{ NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.85],
                            NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightMedium] };
    NSDictionary *attrSel = @{ NSForegroundColorAttributeName: [UIColor whiteColor],
                               NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightBold] };

    self.presetControl = [[UISegmentedControl alloc] initWithItems:@[RO_STR(S_LIGHT), RO_STR(S_BAL), RO_STR(S_MAN)]];
    [self.presetControl setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
    [self.presetControl setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
    [self.presetControl setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
    [self.presetControl setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self.presetControl setTitleTextAttributes:attrSel forState:UIControlStateSelected];
    [self.presetControl addTarget:self action:@selector(presetChanged:) forControlEvents:UIControlEventValueChanged];
    self.presetControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.presetControl];

    self.subControlsContainer = [[UIView alloc] init];
    self.subControlsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.subControlsContainer];

    UILabel *scaleLabel = [[UILabel alloc] init];
    scaleLabel.text = RO_STR(SCALE_LBL);
    scaleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    scaleLabel.textColor = [UIColor whiteColor];
    scaleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:scaleLabel];

    self.scaleSlider = [[UISlider alloc] init];
    self.scaleSlider.minimumValue = 0.10f; self.scaleSlider.maximumValue = 1.0f;
    self.scaleSlider.minimumTrackTintColor = segSelectedTint;
    [self.scaleSlider addTarget:self action:@selector(sliderValueChanged:) forControlEvents:UIControlEventValueChanged];
    self.scaleSlider.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.scaleSlider];

    self.scaleTextField = [[UITextField alloc] init];
    self.scaleTextField.borderStyle = UITextBorderStyleRoundedRect;
    self.scaleTextField.backgroundColor = [UIColor colorWithRed:0.04 green:0.06 blue:0.10 alpha:0.85];
    self.scaleTextField.textColor = [UIColor whiteColor];
    self.scaleTextField.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.scaleTextField.keyboardType = UIKeyboardTypeDecimalPad;
    self.scaleTextField.textAlignment = NSTextAlignmentCenter;
    self.scaleTextField.delegate = self;
    [self.scaleTextField addTarget:self action:@selector(textFieldDidChange:) forControlEvents:UIControlEventEditingChanged];
    self.scaleTextField.translatesAutoresizingMaskIntoConstraints = NO;

    UIToolbar *tb = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    tb.barStyle = UIBarStyleBlack;
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:RO_STR(DONE) style:UIBarButtonItemStyleDone target:self.scaleTextField action:@selector(resignFirstResponder)];
    tb.items = @[flex, done];
    self.scaleTextField.inputAccessoryView = tb;
    [self.subControlsContainer addSubview:self.scaleTextField];

    UILabel *fpsLabel = [[UILabel alloc] init];
    fpsLabel.text = RO_STR(FPS_LBL);
    fpsLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    fpsLabel.textColor = [UIColor whiteColor];
    fpsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:fpsLabel];
    RORainbow(fpsLabel);

    self.fpsControl = [[UISegmentedControl alloc] initWithItems:@[@"30", @"60", @"Tối đa"]];
    [self.fpsControl setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
    [self.fpsControl setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
    [self.fpsControl setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
    [self.fpsControl setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self.fpsControl setTitleTextAttributes:attrSel forState:UIControlStateSelected];
    [self.fpsControl addTarget:self action:@selector(fpsChanged:) forControlEvents:UIControlEventValueChanged];
    self.fpsControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.fpsControl];

    UILabel *textureLabel = [[UILabel alloc] init];
    textureLabel.text = RO_STR(TEX_LBL);
    textureLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    textureLabel.textColor = [UIColor whiteColor];
    textureLabel.adjustsFontSizeToFitWidth = YES; textureLabel.minimumScaleFactor = 0.8;
    textureLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:textureLabel];

    self.textureClampingSwitch = [[UISwitch alloc] init];
    self.textureClampingSwitch.onTintColor = segSelectedTint;
    [self.textureClampingSwitch addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    self.textureClampingSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.textureClampingSwitch];

    UILabel *shadowsLabel = [[UILabel alloc] init];
    shadowsLabel.text = RO_STR(SHD_LBL);
    shadowsLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    shadowsLabel.textColor = [UIColor whiteColor];
    shadowsLabel.adjustsFontSizeToFitWidth = YES; shadowsLabel.minimumScaleFactor = 0.8;
    shadowsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:shadowsLabel];

    self.shadowsSwitch = [[UISwitch alloc] init];
    self.shadowsSwitch.onTintColor = segSelectedTint;
    [self.shadowsSwitch addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    self.shadowsSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.shadowsSwitch];

    UILabel *postFxLabel = [[UILabel alloc] init];
    postFxLabel.text = RO_STR(FX_LBL);
    postFxLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    postFxLabel.textColor = [UIColor whiteColor];
    postFxLabel.adjustsFontSizeToFitWidth = YES; postFxLabel.minimumScaleFactor = 0.8;
    postFxLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:postFxLabel];

    self.postFxSwitch = [[UISwitch alloc] init];
    self.postFxSwitch.onTintColor = segSelectedTint;
    [self.postFxSwitch addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    self.postFxSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.postFxSwitch];

    UILabel *sizeLabel = [[UILabel alloc] init];
    sizeLabel.text = RO_STR(SIZE_LBL);
    sizeLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    sizeLabel.textColor = [UIColor whiteColor];
    sizeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:sizeLabel];

    self.textureSizeControl = [[UISegmentedControl alloc] initWithItems:@[@"4", @"16", @"64", @"128", @"256", @"512"]];
    [self.textureSizeControl setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
    [self.textureSizeControl setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
    [self.textureSizeControl setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
    [self.textureSizeControl setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self.textureSizeControl setTitleTextAttributes:attrSel forState:UIControlStateSelected];
    [self.textureSizeControl addTarget:self action:@selector(fpsChanged:) forControlEvents:UIControlEventValueChanged];
    self.textureSizeControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.textureSizeControl];

    [NSLayoutConstraint activateConstraints:@[
        [sizeLabel.topAnchor constraintEqualToAnchor:self.postFxSwitch.bottomAnchor constant:6],
        [sizeLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [self.textureSizeControl.topAnchor constraintEqualToAnchor:sizeLabel.bottomAnchor constant:3],
        [self.textureSizeControl.leadingAnchor constraintEqualToAnchor:sizeLabel.leadingAnchor],
        [self.textureSizeControl.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],
        [self.textureSizeControl.heightAnchor constraintEqualToConstant:28],
        [self.textureSizeControl.bottomAnchor constraintEqualToAnchor:self.subControlsContainer.bottomAnchor constant:-4]
    ]];

    self.saveExitButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.saveExitButton setTitle:RO_STR(SAVE_EXIT) forState:UIControlStateNormal];
    [self.saveExitButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.saveExitButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    self.saveExitButton.backgroundColor = [UIColor colorWithRed:0.86 green:0.24 blue:0.24 alpha:0.90];
    self.saveExitButton.layer.cornerRadius = 10.0;
    self.saveExitButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    self.saveExitButton.layer.borderWidth = 0.5;
    [self.saveExitButton addTarget:self action:@selector(saveAndExitTapped) forControlEvents:UIControlEventTouchUpInside];
    self.saveExitButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.saveExitButton];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.closeButton setTitle:RO_STR(CLOSE) forState:UIControlStateNormal];
    [self.closeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.closeButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.closeButton.backgroundColor = [UIColor colorWithRed:0.20 green:0.26 blue:0.35 alpha:0.85];
    self.closeButton.layer.cornerRadius = 10.0;
    self.closeButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    self.closeButton.layer.borderWidth = 0.5;
    [self.closeButton addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.closeButton];

    self.discordButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.discordButton setTitle:RO_STR(DISCORD) forState:UIControlStateNormal];
    [self.discordButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.discordButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    self.discordButton.backgroundColor = [UIColor colorWithRed:0.35 green:0.39 blue:0.93 alpha:0.92];
    self.discordButton.layer.cornerRadius = 10.0;
    self.discordButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    self.discordButton.layer.borderWidth = 0.5;
    [self.discordButton addTarget:self action:@selector(discordTapped) forControlEvents:UIControlEventTouchUpInside];
    self.discordButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.discordButton];

    if (@available(iOS 13.0, *)) {
        if ([self.saveExitButton.layer respondsToSelector:@selector(setCornerCurve:)]) {
            self.saveExitButton.layer.cornerCurve = kCACornerCurveContinuous;
            self.closeButton.layer.cornerCurve   = kCACornerCurveContinuous;
            self.discordButton.layer.cornerCurve = kCACornerCurveContinuous;
        }
    }

    UILabel *hintLabel = [[UILabel alloc] init];
    hintLabel.text = RO_STR(HINT);
    hintLabel.font = [UIFont systemFontOfSize:11];
    hintLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.70];
    hintLabel.textAlignment = NSTextAlignmentCenter;
    hintLabel.adjustsFontSizeToFitWidth = YES;
    hintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:hintLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.dialogCard.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.dialogCard.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.dialogCard.widthAnchor  constraintEqualToConstant:750],
        [self.dialogCard.heightAnchor constraintEqualToConstant:550],

        [self.scrollView.topAnchor    constraintEqualToAnchor:self.dialogCard.topAnchor],
        [self.scrollView.leadingAnchor  constraintEqualToAnchor:self.dialogCard.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.dialogCard.trailingAnchor],
        [self.scrollView.bottomAnchor   constraintEqualToAnchor:self.dialogCard.bottomAnchor],

        [self.contentView.topAnchor    constraintEqualToAnchor:self.scrollView.topAnchor],
        [self.contentView.leadingAnchor  constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentView.bottomAnchor   constraintEqualToAnchor:self.scrollView.bottomAnchor],
        [self.contentView.widthAnchor    constraintEqualToAnchor:self.scrollView.widthAnchor],

        [titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:8],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [self.presetControl.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:6],
        [self.presetControl.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.presetControl.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.presetControl.heightAnchor constraintEqualToConstant:28],

        [self.subControlsContainer.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:65],
        [self.subControlsContainer.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.subControlsContainer.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [scaleLabel.topAnchor constraintEqualToAnchor:self.subControlsContainer.topAnchor constant:2],
        [scaleLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [scaleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],

        [self.scaleSlider.topAnchor constraintEqualToAnchor:scaleLabel.bottomAnchor constant:4],
        [self.scaleSlider.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [self.scaleSlider.trailingAnchor constraintEqualToAnchor:self.scaleTextField.leadingAnchor constant:-8],
        [self.scaleTextField.centerYAnchor constraintEqualToAnchor:self.scaleSlider.centerYAnchor],
        [self.scaleTextField.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],
        [self.scaleTextField.widthAnchor  constraintEqualToConstant:62],
        [self.scaleTextField.heightAnchor constraintEqualToConstant:28],

        [fpsLabel.topAnchor constraintEqualToAnchor:self.scaleSlider.bottomAnchor constant:6],
        [fpsLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [fpsLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],

        [self.fpsControl.topAnchor constraintEqualToAnchor:fpsLabel.bottomAnchor constant:3],
        [self.fpsControl.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [self.fpsControl.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],
        [self.fpsControl.heightAnchor constraintEqualToConstant:28],
        [self.fpsControl.bottomAnchor constraintLessThanOrEqualToAnchor:self.subControlsContainer.bottomAnchor constant:-4],

        [textureLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [textureLabel.centerYAnchor constraintEqualToAnchor:self.textureClampingSwitch.centerYAnchor],
        [textureLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.textureClampingSwitch.leadingAnchor constant:-4],
        [self.textureClampingSwitch.topAnchor constraintEqualToAnchor:self.subControlsContainer.topAnchor],
        [self.textureClampingSwitch.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],

        [shadowsLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [shadowsLabel.centerYAnchor constraintEqualToAnchor:self.shadowsSwitch.centerYAnchor],
        [shadowsLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.shadowsSwitch.leadingAnchor constant:-4],
        [self.shadowsSwitch.topAnchor constraintEqualToAnchor:self.textureClampingSwitch.bottomAnchor constant:6],
        [self.shadowsSwitch.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],

        [postFxLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [postFxLabel.centerYAnchor constraintEqualToAnchor:self.postFxSwitch.centerYAnchor],
        [postFxLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.postFxSwitch.leadingAnchor constant:-4],
        [self.postFxSwitch.topAnchor constraintEqualToAnchor:self.shadowsSwitch.bottomAnchor constant:6],
        [self.postFxSwitch.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],

        [self.saveExitButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.saveExitButton.heightAnchor constraintEqualToConstant:34],

        [self.closeButton.topAnchor constraintEqualToAnchor:self.saveExitButton.topAnchor],
        [self.closeButton.leadingAnchor constraintEqualToAnchor:self.saveExitButton.trailingAnchor constant:12],
        [self.closeButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.closeButton.widthAnchor constraintEqualToAnchor:self.saveExitButton.widthAnchor],
        [self.closeButton.heightAnchor constraintEqualToConstant:34],

        [self.discordButton.topAnchor constraintEqualToAnchor:self.saveExitButton.bottomAnchor constant:8],
        [self.discordButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.discordButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.discordButton.heightAnchor constraintEqualToConstant:34],

        [hintLabel.topAnchor constraintEqualToAnchor:self.discordButton.bottomAnchor constant:6],
        [hintLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [hintLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [hintLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-8]
    ]];


    ROFontPicker *fontPicker = [[ROFontPicker alloc] init];
    fontPicker.translatesAutoresizingMaskIntoConstraints = NO;
    fontPicker.tag = 7001;
    [self.contentView addSubview:fontPicker];
    [NSLayoutConstraint activateConstraints:@[
        [fontPicker.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:22],
        [fontPicker.leadingAnchor constraintEqualToAnchor:self.presetControl.leadingAnchor],
        [fontPicker.trailingAnchor constraintEqualToAnchor:self.presetControl.trailingAnchor],
        [fontPicker.heightAnchor constraintEqualToConstant:28]
    ]];
    UILabel *fontTitle = [[UILabel alloc] init];
    fontTitle.text = @"Chọn Font chữ";
    fontTitle.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    fontTitle.textColor = [UIColor colorWithWhite:1.0 alpha:0.70];
    fontTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:fontTitle];
    [NSLayoutConstraint activateConstraints:@[
        [fontTitle.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:5],
        [fontTitle.leadingAnchor constraintEqualToAnchor:self.presetControl.leadingAnchor]
    ]];
    __weak typeof(self) weakSelf = self;
   UILabel *note = [[UILabel alloc] init];
    note.text = @"Chú ý: sau khi chọn xong, bạn cần bấm Lưu và thoát thì mới có tác dụng.";
    note.font = [UIFont systemFontOfSize:10];
    note.textColor = [UIColor systemYellowColor];
    note.adjustsFontSizeToFitWidth = YES;
    note.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:note];
    [NSLayoutConstraint activateConstraints:@[
        [note.topAnchor constraintEqualToAnchor:fontPicker.bottomAnchor constant:4],
        [note.leadingAnchor constraintEqualToAnchor:fontPicker.leadingAnchor],
        [note.trailingAnchor constraintEqualToAnchor:fontPicker.trailingAnchor]
    ]];


[self ro_buildPerf];
}

- (void)ro_buildPerf {
    NSArray *titles = @[@"Nút dọn RAM nổi", @"Tự dọn khi thiếu RAM", @"Hạ FPS khi máy nóng"];
    NSArray *keys = @[@"RO_RamBtn", @"RO_AutoClean", @"RO_Thermal"];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSUInteger i = 0; i < 3; i++) {
        UILabel *l = [[UILabel alloc] init];
        l.text = titles[i];
        l.textColor = [UIColor whiteColor];
        l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        UISwitch *s = [[UISwitch alloc] init];
        s.tag = i;
        s.on = ROPref(keys[i]);
        [s addTarget:self action:@selector(ro_perfChanged:) forControlEvents:UIControlEventValueChanged];
        [stack addArrangedSubview:[[UIStackView alloc] initWithArrangedSubviews:@[l, s]]];
    }
    [self.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.fpsControl.bottomAnchor constant:8],
        [stack.leadingAnchor constraintEqualToAnchor:self.fpsControl.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.fpsControl.trailingAnchor],
        [self.saveExitButton.topAnchor constraintEqualToAnchor:stack.bottomAnchor constant:8]
    ]];
}
- (void)ro_perfChanged:(UISwitch *)s {
    NSArray *keys = @[@"RO_RamBtn", @"RO_AutoClean", @"RO_Thermal"];
    [[NSUserDefaults standardUserDefaults] setBool:s.on forKey:keys[s.tag]];
    ROSyncRAMButton(self.parentViewController.view);
    ROUpdateCap();
}

- (void)loadConfigIntoUI {
    ROConfig *cfg = [ROConfig sharedConfig];
    self.presetControl.selectedSegmentIndex = cfg.presetMode;
    [self applyPresetUIState:cfg.presetMode];
    [self highlightSelectedSegments];
}
- (void)presetChanged:(UISegmentedControl *)sender {
    if (@available(iOS 10.0, *)) {
        if (self.selectionFeedback) [self.selectionFeedback selectionChanged];
        else if ([UISelectionFeedbackGenerator class]) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
    [self applyPresetUIState:(ROPresetMode)sender.selectedSegmentIndex];
    [self highlightSelectedSegments];
}

- (void)fpsChanged:(UISegmentedControl *)sender {
    (void)sender;
    if (@available(iOS 10.0, *)) {
        if (self.selectionFeedback) [self.selectionFeedback selectionChanged];
        else if ([UISelectionFeedbackGenerator class]) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
    [self highlightSelectedSegments];
}
- (void)sliderValueChanged:(UISlider *)sender {
    float r = roundf(sender.value * 100.0f) / 100.0f;
    self.scaleTextField.text = [NSString stringWithFormat:@"%.2f", (double)r];
    if (@available(iOS 10.0, *)) {
        if (self.selectionFeedback) [self.selectionFeedback selectionChanged];
        else if ([UISelectionFeedbackGenerator class]) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
}
- (void)textFieldDidChange:(UITextField *)tf {
    float v = [[tf.text stringByReplacingOccurrencesOfString:@"," withString:@"."] floatValue];
    if (v >= 0.099f && v <= 1.001f) [self.scaleSlider setValue:v animated:YES];
}
- (void)toggleChanged:(UISwitch *)sender {
    (void)sender;
    if (@available(iOS 10.0, *)) {
        if (self.impactLight) [self.impactLight impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }
}
- (void)textFieldDidEndEditing:(UITextField *)tf {
    float v = [[tf.text stringByReplacingOccurrencesOfString:@"," withString:@"."] floatValue];
    if (v >= 0.099f && v <= 1.001f) self.scaleSlider.value = v;
    else self.scaleTextField.text = [NSString stringWithFormat:@"%.2f", (double)self.scaleSlider.value];
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; return YES; }

- (void)applyPresetUIState:(ROPresetMode)mode {
    ROConfig *cfg = [ROConfig sharedConfig];
    if (mode == ROPresetModePotato) {
        self.subControlsContainer.userInteractionEnabled = NO;
        self.subControlsContainer.alpha = 0.45;
        self.scaleTextField.text = @"0.10"; self.scaleSlider.value = 0.10f;
        self.textureClampingSwitch.on = YES; self.shadowsSwitch.on = YES; self.postFxSwitch.on = YES;
        self.fpsControl.selectedSegmentIndex = 0;
        self.textureSizeControl.selectedSegmentIndex = 0;
    } else if (mode == ROPresetModeBalanced) {
        self.subControlsContainer.userInteractionEnabled = NO;
        self.subControlsContainer.alpha = 0.45;
        self.scaleTextField.text = @"1.00"; self.scaleSlider.value = 1.00f;
        self.textureClampingSwitch.on = NO; self.shadowsSwitch.on = NO; self.postFxSwitch.on = NO;
        self.fpsControl.selectedSegmentIndex = UISegmentedControlNoSegment;
        self.textureSizeControl.selectedSegmentIndex = 5;
    } else {
        NSUInteger dim = cfg.maxTextureDimension;
        self.textureSizeControl.selectedSegmentIndex = dim <= 4 ? 0 : dim <= 16 ? 1 : dim <= 64 ? 2 : dim <= 128 ? 3 : dim <= 256 ? 4 : 5;
        self.subControlsContainer.userInteractionEnabled = YES;
        self.subControlsContainer.alpha = 1.0;
        self.scaleTextField.text = [NSString stringWithFormat:@"%.2f", cfg.resolutionScale];
        self.scaleSlider.value = (float)cfg.resolutionScale;
        self.textureClampingSwitch.on = cfg.textureClampingEnabled;
        self.shadowsSwitch.on = cfg.disableShadows;
        self.postFxSwitch.on = cfg.disablePostFX;
        if (cfg.targetFPS == 30)      self.fpsControl.selectedSegmentIndex = 0;
        else if (cfg.targetFPS == 60) self.fpsControl.selectedSegmentIndex = 1;
        else                          self.fpsControl.selectedSegmentIndex = 2;
    }
    [self highlightSelectedSegments];
}

- (void)highlightSelectedSegments {
    UIColor *segSelectedTint = [UIColor colorWithRed:0.22 green:0.52 blue:1.0 alpha:1.0];
    UIColor *segNormalTint   = [UIColor colorWithRed:0.14 green:0.18 blue:0.28 alpha:1.0];
    UIImage *selImg  = ROSegmentedTintImage(segSelectedTint, CGSizeMake(1, 1));
    UIImage *normImg = ROSegmentedTintImage(segNormalTint,   CGSizeMake(1, 1));

    NSDictionary *attr = @{ NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.85],
                            NSFontAttributeName: ROFont(12, UIFontWeightMedium)  };
    NSDictionary *attrSel = @{ NSForegroundColorAttributeName: [UIColor whiteColor],
                               NSFontAttributeName: ROFont(12, UIFontWeightBold)  };

    void (^apply)(UISegmentedControl *) = ^(UISegmentedControl *sc) {
        if (!sc) return;
        [sc setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
        [sc setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
        [sc setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
        [sc setTitleTextAttributes:attr forState:UIControlStateNormal];
        [sc setTitleTextAttributes:attrSel forState:UIControlStateSelected];
        [sc setNeedsLayout];
        [sc layoutIfNeeded];
    };

    apply(self.presetControl);
    apply(self.fpsControl);
    apply(self.textureSizeControl);
}

- (void)saveAndExitTapped {
    float scale = [[self.scaleTextField.text stringByReplacingOccurrencesOfString:@"," withString:@"."] floatValue];
    if (scale < 0.099 || scale > 1.001) {
        if (@available(iOS 10.0, *)) {
            if ([UINotificationFeedbackGenerator class])
                [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeError];
        }
        UIAlertController *a = [UIAlertController alertControllerWithTitle:RO_STR(ERR_TITLE)
                                                                   message:RO_STR(ERR_MSG)
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:RO_STR(OK) style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    if (@available(iOS 10.0, *)) {
        if (self.impactMedium) [self.impactMedium impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    }
    ROConfig *cfg = [ROConfig sharedConfig];
    ROPresetMode selected = (ROPresetMode)self.presetControl.selectedSegmentIndex;
    cfg.presetMode = selected;
    if (selected == ROPresetModeManual) {
        cfg.resolutionScale = (CGFloat)scale;
        cfg.textureClampingEnabled = self.textureClampingSwitch.on;
        static const NSUInteger sizes[] = {4, 16, 64, 128, 256, 512};
        NSInteger idx = self.textureSizeControl.selectedSegmentIndex;
        cfg.maxTextureDimension = (idx >= 0 && idx < 6) ? sizes[idx] : 512;
        cfg.disableShadows = self.shadowsSwitch.on;
        cfg.disablePostFX  = self.postFxSwitch.on;
        NSInteger fi = self.fpsControl.selectedSegmentIndex;
        cfg.targetFPS = (fi == 0) ? 30 : (fi == 1) ? 60 : 0;
    } else {
        [cfg applyPreset:selected];
    }
    [cfg save];
    [ROFastFlags writeFastFlagsConfigurationWithError:nil];

    UIAlertController *exitAlert = [UIAlertController alertControllerWithTitle:RO_STR(SAVED_T)
                                                                        message:RO_STR(SAVED_M)
                                                                 preferredStyle:UIAlertControllerStyleAlert];
    [exitAlert addAction:[UIAlertAction actionWithTitle:RO_STR(QUIT_NOW) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        (void)a; ROMarkCleanExit(); exit(0);
    }]];
    __weak typeof(self) weakSelf = self;
    [exitAlert addAction:[UIAlertAction actionWithTitle:RO_STR(LATER) style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        (void)a; [weakSelf dismissMenu];
    }]];
    [self presentViewController:exitAlert animated:YES completion:nil];
}

- (void)resetTapped {
    for (NSString *k in @[@"RO_RamBtn", @"RO_AutoClean", @"RO_Thermal"]) [[NSUserDefaults standardUserDefaults] removeObjectForKey:k]; ROSyncRAMButton(nil);
    [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:kROFontKey];
    ROFontPicker *fp = (ROFontPicker *)[self.contentView viewWithTag:7001];
    fp.selectedSegmentIndex = 0;
    [fp refresh];
    ROApplyFonts(self.dialogCard);
    ROApplyFonts(ROHudLabel);

    self.presetControl.selectedSegmentIndex = ROPresetModeBalanced;
    [self applyPresetUIState:ROPresetModeBalanced];
    [self highlightSelectedSegments];
    [self saveAndExitTapped];
}
- (void)discordTapped {
    if (@available(iOS 10.0, *)) {
        if (self.impactLight) [self.impactLight impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }
    NSURL *url = [NSURL URLWithString:RO_STR(URL_DISCORD)];
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}
- (void)closeTapped {
    if (@available(iOS 10.0, *)) {
        if (self.impactLight) [self.impactLight impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }
    [self dismissMenu];
}

- (void)presentInParent:(UIViewController *)parent {
    _isDismissing = NO;
    self.view.userInteractionEnabled = YES;
    self.view.alpha = 0.0;
    [parent addChildViewController:self];
    [parent.view addSubview:self.view];
    
    CGRect sceneBounds = parent.view.bounds;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = parent.view.window.windowScene;
        if (scene) sceneBounds = scene.coordinateSpace.bounds;
    }
    self.view.frame = sceneBounds;
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    
    [self.view layoutIfNeeded];
    self.dialogCard.transform = CGAffineTransformScale([self cardTransform], 0.86, 0.86);
    [self didMoveToParentViewController:parent];
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.80 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.view.alpha = 1.0;
        self.dialogCard.transform = [self cardTransform];
    } completion:nil];
}
- (void)dismissMenu {
    if (_isDismissing) return;
    _isDismissing = YES;
    [self.scaleTextField resignFirstResponder];
    self.view.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self.view.alpha = 0.0;
        self.dialogCard.transform = CGAffineTransformScale([self cardTransform], 0.90, 0.90);
    } completion:^(BOOL f) {
        (void)f;
        [self willMoveToParentViewController:nil];
        [self.view removeFromSuperview];
        [self removeFromParentViewController];
        if (self.onDismiss) self.onDismiss();
    }];
}
@end

static UIViewController * _Nullable ROGameViewController(void) {
    UIWindow *game = nil;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w.hidden || w.windowLevel != UIWindowLevelNormal || !w.rootViewController) continue;
            if (!game || w.isKeyWindow) game = w;
        }
    }
    UIViewController *vc = game.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed &&
           ![vc.presentedViewController isKindOfClass:[UIAlertController class]]) {
        vc = vc.presentedViewController;
    }
    return vc;
}

@interface ROOverlayContainerViewController : UIViewController
@property (nonatomic, assign) UIInterfaceOrientationMask lastMask;
@end

@implementation ROOverlayContainerViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIViewController *game = ROGameViewController();
    return game ? game.supportedInterfaceOrientations : UIInterfaceOrientationMaskAll;
}
- (BOOL)shouldAutorotate {
    UIViewController *game = ROGameViewController();
    return game ? game.shouldAutorotate : YES;
}
- (BOOL)prefersStatusBarHidden {
    return ROGameViewController().prefersStatusBarHidden;
}
- (BOOL)prefersHomeIndicatorAutoHidden {
    return ROGameViewController().prefersHomeIndicatorAutoHidden;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        (void)t;
        [weakSelf refreshOrientation];
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)refreshOrientation {
    UIInterfaceOrientationMask mask = self.supportedInterfaceOrientations;
    if (mask == self.lastMask) return;
    self.lastMask = mask;
    [self setNeedsStatusBarAppearanceUpdate];
    if (@available(iOS 16.0, *)) {
        [self setNeedsUpdateOfSupportedInterfaceOrientations];
    } else {
        [UIViewController attemptRotationToDeviceOrientation];
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c {
    [super viewWillTransitionToSize:size withTransitionCoordinator:c];
    [c animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        (void)ctx;
        [self.view setNeedsLayout]; [self.view layoutIfNeeded];
        ROLayoutHud();
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        (void)ctx;
        ROLayoutHud();
    }];
}
@end

// ============================================================
// PASS THROUGH WINDOW (chỉ chứa icon menu + menu)
// ============================================================

@interface ROPassThroughWindow : UIWindow
@property (nonatomic, strong) ROFloatingButton *floatingButton;
@property (nonatomic, strong, nullable) ROMenuViewController *menuViewController;
+ (instancetype)sharedWindow;
+ (void)initializeOverlay;
- (void)toggleMenu;
@end

@implementation ROPassThroughWindow
+ (instancetype)sharedWindow {
    static ROPassThroughWindow *s = nil; static dispatch_once_t t;
    dispatch_once(&t, ^{
        UIWindowScene *activeScene = nil;
        if (@available(iOS 13.0, *)) {
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if (sc.activationState == UISceneActivationStateForegroundActive && [sc isKindOfClass:[UIWindowScene class]]) {
                    activeScene = (UIWindowScene *)sc; break;
                }
            }
            if (!activeScene) {
                for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                    if ([sc isKindOfClass:[UIWindowScene class]]) { activeScene = (UIWindowScene *)sc; break; }
                }
            }
        }
        if (activeScene) {
            s = [[ROPassThroughWindow alloc] initWithWindowScene:activeScene];
            s.frame = activeScene.coordinateSpace.bounds;
        } else {
            s = [[ROPassThroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        }
        s.windowLevel = UIWindowLevelAlert + 100.0;
        s.backgroundColor = [UIColor clearColor];
        s.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        ROOverlayContainerViewController *rootVC = [[ROOverlayContainerViewController alloc] init];
        rootVC.view.backgroundColor = [UIColor clearColor];
        rootVC.view.userInteractionEnabled = YES;
        rootVC.view.frame = s.bounds;
        rootVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        s.rootViewController = rootVC;

        ROFloatingButton *btn = [[ROFloatingButton alloc] initWithFrame:CGRectMake(20, 100, 50, 50)];
        s.floatingButton = btn;
        [rootVC.view addSubview:btn];

        __weak typeof(s) weakW = s;
        btn.tapHandler = ^{ [weakW toggleMenu]; };

        if (@available(iOS 13.0, *)) {
            if (!s.windowScene) {
                __block id<NSObject> obs = nil;
                obs = [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
                    if (@available(iOS 13.0, *)) {
                        if ([n.object isKindOfClass:[UIWindowScene class]] && !s.windowScene) {
                            UIWindowScene *sc = (UIWindowScene *)n.object;
                            s.windowScene = sc;
                            s.frame = sc.coordinateSpace.bounds;
                            s.rootViewController.view.frame = s.bounds;
                            s.hidden = NO;
                            if (obs) { [[NSNotificationCenter defaultCenter] removeObserver:obs]; obs = nil; }
                        }
                    }
                }];
            }
        }
        s.hidden = NO;
    });
    return s;
}

+ (void)initializeOverlay { dispatch_async(dispatch_get_main_queue(), ^{ [ROPassThroughWindow sharedWindow]; }); }
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeFirstResponder { return NO; }

- (void)layoutSubviews {
    [super layoutSubviews];
    if (@available(iOS 13.0, *)) {
        if (self.windowScene) {
            CGRect b = self.windowScene.coordinateSpace.bounds;
            if (!CGRectEqualToRect(self.frame, b)) {
                self.frame = b;
            }
        }
    }
}

- (void)toggleMenu {
    if (@available(iOS 13.0, *)) {
        if (!self.windowScene) {
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if (sc.activationState == UISceneActivationStateForegroundActive && [sc isKindOfClass:[UIWindowScene class]]) {
                    self.windowScene = (UIWindowScene *)sc; break;
                }
            }
        }
        if (self.windowScene) {
            self.frame = self.windowScene.coordinateSpace.bounds;
        }
    } else {
        self.frame = [UIScreen mainScreen].bounds;
    }
    self.rootViewController.view.frame = self.bounds;

    if (self.menuViewController) {
        [self.menuViewController dismissMenu];
    } else {
        ROMenuViewController *menu = [[ROMenuViewController alloc] init];
        self.menuViewController = menu;
        __weak typeof(self) weakSelf = self;
        menu.onDismiss = ^{ weakSelf.menuViewController = nil; };
        [menu presentInParent:self.rootViewController];
        [self.rootViewController.view bringSubviewToFront:self.floatingButton];
        if (ROMemView) [self.rootViewController.view bringSubviewToFront:ROMemView];
    }
}
- (nullable UIView *)hitTest:(CGPoint)point withEvent:(nullable UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (ROMemView && [hit isDescendantOfView:ROMemView]) return hit;

    if (self.menuViewController) {
        UIViewController *pv = self.menuViewController.presentedViewController
                             ?: self.rootViewController.presentedViewController;
        if (pv && (hit == pv.view || [hit isDescendantOfView:pv.view])) return hit;
    }

    if (self.floatingButton && !self.floatingButton.hidden &&
        (hit == self.floatingButton || [hit isDescendantOfView:self.floatingButton])) {
        return hit;
    }

    if (self.menuViewController) {
        UIView *card = self.menuViewController.dialogCard;
        if (hit && card && (hit == card || [hit isDescendantOfView:card])) {
            return hit;
        }
    }

    return nil;
}
@end

// ============================================================
// TOGGLE GESTURE
// ============================================================

@interface ROToggleGesture : NSObject <UIGestureRecognizerDelegate>
@end
@implementation ROToggleGesture
+ (instancetype)shared {
    static ROToggleGesture *g; static dispatch_once_t t;
    dispatch_once(&t, ^{ g = [ROToggleGesture new]; });
    return g;
}
- (void)attach:(UIWindow *)window {
    static const void *kAdded = &kAdded;
    if (!window || objc_getAssociatedObject(window, kAdded)) return;
    UITapGestureRecognizer *t = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggle:)];
    t.numberOfTouchesRequired = 3;
    t.numberOfTapsRequired = 2;
    t.cancelsTouchesInView = NO;
    t.delaysTouchesEnded = NO;
    t.delegate = self;
    [window addGestureRecognizer:t];
    objc_setAssociatedObject(window, kAdded, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)windowShown:(NSNotification *)note { if ([note.object isKindOfClass:[UIWindow class]]) [self attach:note.object]; }
- (void)start {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowShown:) name:UIWindowDidBecomeVisibleNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowShown:) name:UIWindowDidBecomeKeyNotification object:nil];
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]])
            for (UIWindow *w in ((UIWindowScene *)sc).windows) [self attach:w];
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    (void)a; (void)b; return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer; (void)otherGestureRecognizer;
    return NO;
}
- (void)toggle:(UITapGestureRecognizer *)tap {
    (void)tap;
    ROPassThroughWindow *overlay = [ROPassThroughWindow sharedWindow];
    
    BOOL menuVisible = overlay.floatingButton && !overlay.floatingButton.hidden;
    
    if (menuVisible) {
        if (overlay.menuViewController) {
            [overlay.menuViewController dismissMenu];
        }
        overlay.floatingButton.hidden = YES;
        ROOverlayHidden = YES; ROSyncRAMButton(nil);
    } else {
        overlay.floatingButton.hidden = NO;
        ROOverlayHidden = NO; ROSyncRAMButton(nil);
        ROLayoutHud();
    }
}
@end

// ============================================================
// SAFE MODE + FPS CAP + HUD START
// ============================================================

static BOOL ROSafeModeTriggered = NO;
static int  ROFrameCount = 0;
static id (*ROOrigNextDrawable)(id, SEL);

static void ROSafeModeCheck(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSInteger crashes = [d boolForKey:@"RO_Running"] ? [d integerForKey:@"RO_Crashes"] + 1 : 0;
    if (crashes >= 2) {
        [[ROConfig sharedConfig] applyPreset:ROPresetModeBalanced];
        [[ROConfig sharedConfig] save];
        ROSafeModeTriggered = YES;
        [d setInteger:0 forKey:kROFontKey];
        crashes = 0;
    }
    [d setInteger:crashes forKey:@"RO_Crashes"];
    [d setBool:YES forKey:@"RO_Running"];
    [d synchronize];
    void (^mark)(NSString *, BOOL) = ^(NSString *name, BOOL running) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            [d setBool:running forKey:@"RO_Running"];
            [d synchronize];
        }];
    };
    mark(UIApplicationWillResignActiveNotification, NO);
    mark(UIApplicationDidBecomeActiveNotification, YES);
}
static void ROMarkCleanExit(void) {
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"RO_Running"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
static void ROInstallFPSCap(void) {
    NSInteger fps = [ROConfig sharedConfig].targetFPS;
    if (fps != 30 && fps != 60) return;
    Class c = [CADisplayLink class];
    Method add = class_getInstanceMethod(c, @selector(addToRunLoop:forMode:));
    Method set = class_getInstanceMethod(c, @selector(setPreferredFramesPerSecond:));
    if (!add || !set) return;
    void (*origSet)(id, SEL, NSInteger) = (void (*)(id, SEL, NSInteger))method_getImplementation(set);
    void (*origAdd)(id, SEL, NSRunLoop *, NSRunLoopMode) = (void (*)(id, SEL, NSRunLoop *, NSRunLoopMode))method_getImplementation(add);
    method_setImplementation(set, imp_implementationWithBlock(^(CADisplayLink *l, NSInteger v) {
        (void)v; origSet(l, @selector(setPreferredFramesPerSecond:), fps);
    }));
    method_setImplementation(add, imp_implementationWithBlock(^(CADisplayLink *l, NSRunLoop *loop, NSRunLoopMode mode) {
        origSet(l, @selector(setPreferredFramesPerSecond:), fps);
        origAdd(l, @selector(addToRunLoop:forMode:), loop, mode);
    }));
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
    Method range = class_getInstanceMethod(c, NSSelectorFromString(@"setPreferredFrameRateRange:"));
    if (range) {
        void (*origRange)(id, SEL, CAFrameRateRange) = (void (*)(id, SEL, CAFrameRateRange))method_getImplementation(range);
        SEL rangeSel = method_getName(range);
        method_setImplementation(range, imp_implementationWithBlock(^(CADisplayLink *l, CAFrameRateRange r) {
            (void)r; CAFrameRateRange capped = {(float)fps, (float)fps, (float)fps};
            origRange(l, rangeSel, capped);
        }));
    }
#pragma clang diagnostic pop
}
static id ROCountingNextDrawable(id self, SEL _cmd) {
    __atomic_fetch_add(&ROFrameCount, 1, __ATOMIC_RELAXED);
    return ROOrigNextDrawable(self, _cmd);
}
static void ROSharpen(UIView *view) {
    if (fabs(view.contentScaleFactor - RORealScale) > 0.001) {
        if ([view isKindOfClass:[UILabel class]] || [view isKindOfClass:[UITextField class]] ||
            [NSStringFromClass([view class]) containsString:@"Text"]) {
            view.contentScaleFactor = RORealScale;
            view.layer.contentsScale = RORealScale;
            [view setNeedsDisplay];
        }
    }
    view.layer.rasterizationScale = RORealScale;
    for (UIView *sub in view.subviews) ROSharpen(sub);
}

static void ROStartHUD(void) {
    if (RORealScale > 0) {
        NSTimer *sharp = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
            (void)t;
            ROPassThroughWindow *overlay = [ROPassThroughWindow sharedWindow];
            if (!overlay.hidden) ROSharpen(overlay);
        }];
        [[NSRunLoop mainRunLoop] addTimer:sharp forMode:NSRunLoopCommonModes];
    }
    Method m = class_getInstanceMethod([CAMetalLayer class], @selector(nextDrawable));
    if (m) {
        ROOrigNextDrawable = (id (*)(id, SEL))method_getImplementation(m);
        method_setImplementation(m, (IMP)ROCountingNextDrawable);
    }

    ROAttachHud([ROPassThroughWindow sharedWindow]);
    ROSyncRAMButton([ROPassThroughWindow sharedWindow].rootViewController.view);
    UILabel *hud = ROHudLabel;

    NSArray<NSString *> *modeNames = @[RO_STR(MODE_POT), RO_STR(MODE_BAL), RO_STR(MODE_MAN)];
    NSString *mode = modeNames[MIN((NSUInteger)2, (NSUInteger)[ROConfig sharedConfig].presetMode)];
    __block CFTimeInterval last = CACurrentMediaTime();
    NSTimer *timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        (void)t;
        CFTimeInterval now = CACurrentMediaTime();
        int frames = __atomic_exchange_n(&ROFrameCount, 0, __ATOMIC_RELAXED);
        task_vm_info_data_t info;
        mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
        double mb = 0;
        if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS)
            mb = info.phys_footprint / 1048576.0;
        hud.text = [NSString stringWithFormat:RO_STR(FPS_FMT), frames / MAX(0.001, now - last), mb, mode];
        last = now;
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];

    if (ROSafeModeTriggered) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:RO_STR(SAFE_T)
                                                                   message:RO_STR(SAFE_M)
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:RO_STR(OK) style:UIAlertActionStyleDefault handler:nil]];
        for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                if (w.isKeyWindow) { [w.rootViewController presentViewController:a animated:YES completion:nil]; return; }
            }
        }
    }
}

void ROInitializeUI(void);
void ROInitializeUI(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{
        [ROPassThroughWindow initializeOverlay];
        dispatch_async(dispatch_get_main_queue(), ^{
            ROStartHUD();
            [[ROToggleGesture shared] start];
            [[ROToggleGesture shared] attach:[ROPassThroughWindow sharedWindow]];
        });
    });
}

__attribute__((constructor))
static void ROOptimizerEntry(void) {
    NSLog(@"[RobloxOptimizer] Initializing...");
    ROConfig *config = [ROConfig sharedConfig];
    NSLog(@"[RobloxOptimizer] Preset=%ld scale=%.2f maxTex=%lu",
          (long)config.presetMode, (double)config.resolutionScale,
          (unsigned long)config.maxTextureDimension);
    ROSafeModeCheck();
    ROInstallFPSCap();
    ROInstallSmoothing();
    if (config.presetMode != ROPresetModeBalanced) ROInstallMetalHooks();    ROInstallGameFontHook();
    ROInstallResolutionHooks();
    NSError *err = nil;
    if (![ROFastFlags writeFastFlagsConfigurationWithError:&err])
        NSLog(@"[RobloxOptimizer] FastFlags write error: %@", err);

    __block id<NSObject> obs = nil;
    obs = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                           object:nil
                                                            queue:[NSOperationQueue mainQueue]
                                                       usingBlock:^(NSNotification *n) {
        (void)n;
        ROInitializeUI();
        if (obs) { [[NSNotificationCenter defaultCenter] removeObserver:obs]; obs = nil; }
    }];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
            ROInitializeUI();
            if (obs) { [[NSNotificationCenter defaultCenter] removeObserver:obs]; obs = nil; }
        }
    });
}

NS_ASSUME_NONNULL_END
