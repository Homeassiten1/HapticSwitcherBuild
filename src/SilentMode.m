//
//  SilentMode.m  (v4.5)
//  静音 / 响铃。
//
//  已知铁证（真机日志）：
//   v4.2  n=50，getSilentMode / setSilentMode: / setSilentMode:error: 全 0；methodSignatureForSelector: 会硬崩。
//   v4.3  加方法表门禁后不崩了，但 attributeForKey:@"SilentMode" = nil，setAttribute 没料。
//   v4.4  改用铃声音量（Ringtone）类别 —— 一定能调（方法表里有），语义是"铃声调到 0"。
//
//  v4.5 从 iOS 17 的 MediaExperience/AVSystemController 头文件里查到，静音真身是这四个：
//        - (bool)getSilentMode;
//        - (bool)getSilentMode:(bool*)arg1 error:(id*)arg2;
//        - (bool)setSilentMode:(bool)arg1 untilTime:(id)arg2 reason:(id)arg3 clientType:(unsigned int)arg4;
//        （SpringBoard 的 SBRingerControl 也是这么调的）
//  16.2 只验证过前两个的旧形式，**四参数那个从没试过** —— 本版先试它；
//  存在就走真·静音（拨片语义、全局一致），不存在才退回 4.4 的铃声音量。
//  另外用 ToneLibrary 的 TLSilentModeController 读系统真实状态（走 notify token，不发 XPC）。
//

#import "SilentMode.h"
#import "HapticPrefs.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <string.h>
#import <ctype.h>

static NSString *const kClsName = @"AVSystemController";
static NSString *const kRingerCategory = @"Ringtone";
static NSString *const kSavedVolKey = @"HMSavedRingerVolume";
static const float kSilentEps = 0.005f;

#pragma mark - 找类 / 拿单例

static NSString *HMLoadClass(void) {
    static NSString *loaded = nil;
    static BOOL tried = NO;
    if (tried) return loaded;
    tried = YES;

    if (NSClassFromString(kClsName)) { loaded = @"resident"; return loaded; }

    const char *paths[] = {
        "/System/Library/PrivateFrameworks/Celestial.framework/Celestial",
        "/System/Library/PrivateFrameworks/MediaExperience.framework/MediaExperience",
        "/System/Library/PrivateFrameworks/AVFCore.framework/AVFCore",
        "/System/Library/Frameworks/AVFoundation.framework/AVFoundation",
    };
    for (int i = 0; i < (int)(sizeof(paths) / sizeof(paths[0])); i++) {
        void *h = dlopen(paths[i], RTLD_LAZY | RTLD_GLOBAL);
        if (h && NSClassFromString(kClsName)) {
            loaded = [NSString stringWithFormat:@"dlopen:%s", paths[i]];
            return loaded;
        }
    }
    return nil;
}

static id HMSilentSharedController(void) {
    static id inst = nil;
    static BOOL tried = NO;
    if (tried) return inst;
    tried = YES;

    HMLoadClass();
    Class c = NSClassFromString(kClsName);
    if (!c) return nil;
    if (!class_getClassMethod(c, @selector(sharedAVSystemController))) return nil;

    @try {
        inst = ((id (*)(id, SEL))objc_msgSend)((id)c, @selector(sharedAVSystemController));
    } @catch (NSException *e) {
        inst = nil;
    }
    return inst;
}

/// 方法表门禁：只有真的实现了这个方法（且参数个数对得上）才返回 YES
static BOOL HMHas(id obj, SEL sel, int explicitArgs) {
    if (!obj || !sel) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NO;
    if (explicitArgs >= 0 && method_getNumberOfArguments(m) != (unsigned)(2 + explicitArgs)) return NO;
    return YES;
}

static BOOL HMSelExists(id obj, NSString *name, int explicitArgs) {
    return HMHas(obj, NSSelectorFromString(name), explicitArgs);
}

static void HMLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [[HapticPrefs shared] appendLog:s];
}

#pragma mark - 真·静音 API

/// 返回 1/0 = 真·静音状态；-1 = 这个 API 不存在或读失败
static int HMTrueSilentGet(NSString **src) {
    id svc = HMSilentSharedController();
    if (!svc) return -1;

    if (HMHas(svc, @selector(getSilentMode), 0)) {
        BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(svc, @selector(getSilentMode));
        if (src) *src = @"getSilentMode";
        return b ? 1 : 0;
    }
    if (HMSelExists(svc, @"getSilentMode:error:", 2)) {
        BOOL v = 0;
        int slot[8] = {0};
        void *ep = slot;
        BOOL ok = ((BOOL (*)(id, SEL, BOOL *, void *))objc_msgSend)(svc,
                    NSSelectorFromString(@"getSilentMode:error:"), &v, ep);
        if (ok) { if (src) *src = @"getSilentMode:error:"; return v ? 1 : 0; }
    }
    if (HMSelExists(svc, @"getSilentMode:", 1)) {
        BOOL v = 0;
        BOOL ok = ((BOOL (*)(id, SEL, BOOL *))objc_msgSend)(svc,
                    NSSelectorFromString(@"getSilentMode:"), &v);
        if (ok) { if (src) *src = @"getSilentMode:"; return v ? 1 : 0; }
    }
    return -1;
}

/// 返回 0 成功；-1 API 不存在；-4 调用返回 NO
static int HMTrueSilentSet(int silent, NSString **used) {
    id svc = HMSilentSharedController();
    if (!svc) return -1;

    SEL s4 = NSSelectorFromString(@"setSilentMode:untilTime:reason:clientType:");
    if (HMHas(svc, s4, 4)) {
        BOOL ok = ((BOOL (*)(id, SEL, BOOL, id, id, unsigned int))objc_msgSend)(svc, s4,
                    silent ? YES : NO, nil, @"HapticSwitcher", 1u);
        if (used) *used = @"setSilentMode:untilTime:reason:clientType:";
        return ok ? 0 : -4;
    }
    SEL s3 = NSSelectorFromString(@"setSilentMode:untilTime:");
    if (HMHas(svc, s3, 2)) {
        BOOL ok = ((BOOL (*)(id, SEL, BOOL, id))objc_msgSend)(svc, s3, silent ? YES : NO, nil);
        if (used) *used = @"setSilentMode:untilTime:";
        return ok ? 0 : -4;
    }
    if (HMHas(svc, @selector(setSilentMode:error:), 2)) {
        int slot[8] = {0};
        void *ep = slot;
        BOOL ok = ((BOOL (*)(id, SEL, BOOL, void *))objc_msgSend)(svc,
                    @selector(setSilentMode:error:), silent ? YES : NO, ep);
        if (used) *used = @"setSilentMode:error:";
        return ok ? 0 : -4;
    }
    if (HMHas(svc, @selector(setSilentMode:), 1)) {
        BOOL ok = ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(svc,
                    @selector(setSilentMode:), silent ? YES : NO);
        if (used) *used = @"setSilentMode:";
        return ok ? 0 : -4;
    }
    return -1;
}

#pragma mark - ToneLibrary 读（TLSilentModeController）

/// 返回 1/0；-1 不可用。raw 回传原始值
static int HMToneSilentGet(long long *raw) {
    static Class tls = Nil;
    static BOOL tried = NO;
    if (!tried) {
        tried = YES;
        dlopen("/System/Library/PrivateFrameworks/ToneLibrary.framework/ToneLibrary", RTLD_LAZY);
        tls = NSClassFromString(@"TLSilentModeController");
    }
    if (!tls) return -1;
    if (!class_getClassMethod(tls, @selector(sharedSilentModeController))) return -1;

    id inst = nil;
    @try {
        inst = ((id (*)(id, SEL))objc_msgSend)((id)tls, @selector(sharedSilentModeController));
    } @catch (NSException *e) { inst = nil; }
    if (!inst) return -1;
    if (![inst respondsToSelector:@selector(silentModeStatus)]) return -1;

    long long st = ((long long (*)(id, SEL))objc_msgSend)(inst, @selector(silentModeStatus));
    if (raw) *raw = st;
    return (st == 0) ? 0 : 1;
}

#pragma mark - 铃声音量（兜底方案）

static BOOL HMReadRingerVolume(float *out) {
    id svc = HMSilentSharedController();
    if (!svc) return NO;

    SEL sel = @selector(getVolume:forCategory:);
    if (HMHas(svc, sel, 2)) {
        float v = -1.0f;
        BOOL ok = ((BOOL (*)(id, SEL, float *, id))objc_msgSend)(svc, sel, &v, kRingerCategory);
        if (ok) { if (out) *out = v; return YES; }
    }
    SEL sel2 = @selector(getVolume:forCategory:mode:);
    if (HMHas(svc, sel2, 3)) {
        float v = -1.0f;
        id mode = nil;
        BOOL ok = ((BOOL (*)(id, SEL, float *, id, id *))objc_msgSend)(svc, sel2, &v, kRingerCategory, &mode);
        if (ok) { if (out) *out = v; return YES; }
    }
    return NO;
}

static BOOL HMWriteRingerVolume(float v, NSString **used) {
    id svc = HMSilentSharedController();
    if (!svc) return NO;

    SEL sel = @selector(setVolumeTo:forCategory:);
    if (HMHas(svc, sel, 2)) {
        if (used) *used = @"setVolumeTo:forCategory:";
        return ((BOOL (*)(id, SEL, float, id))objc_msgSend)(svc, sel, v, kRingerCategory);
    }
    SEL sel2 = @selector(setVolumeTo:forCategory:mode:);
    if (HMHas(svc, sel2, 3)) {
        if (used) *used = @"setVolumeTo:forCategory:mode:";
        return ((BOOL (*)(id, SEL, float, id, id))objc_msgSend)(svc, sel2, v, kRingerCategory, nil);
    }
    return NO;
}

static BOOL HMForceZero(NSString **used) {
    id svc = HMSilentSharedController();
    if (!svc) return NO;
    SEL sel = @selector(changeVolumeBy:forCategory:);
    if (!HMHas(svc, sel, 2)) return NO;
    if (used) *used = @"changeVolumeBy:forCategory:";
    return ((BOOL (*)(id, SEL, float, id))objc_msgSend)(svc, sel, -1.0f, kRingerCategory);
}

#pragma mark - 读

int HMSilentGet(NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";
        if (!HMSilentSharedController()) {
            if (detail) *detail = [NSString stringWithFormat:@"FAIL-no-class(%@)", HMLoadClass() ?: @"nil"];
            return -1;
        }

        // 1) 真·静音 API
        NSString *src = nil;
        int t = HMTrueSilentGet(&src);
        if (t >= 0) {
            if (detail) *detail = src ?: @"true";
            return t;
        }

        // 2) ToneLibrary（notify token，读的是系统真实静音状态）
        long long raw = -999;
        int tone = HMToneSilentGet(&raw);
        if (tone >= 0) {
            if (detail) *detail = [NSString stringWithFormat:@"ToneLib(%lld)", raw];
            return tone;
        }

        // 3) 兜底：铃声量 0 就算静音
        float v = -1.0f;
        if (HMReadRingerVolume(&v)) {
            if (detail) *detail = [NSString stringWithFormat:@"音量(%.3f)", v];
            return (v <= kSilentEps) ? 1 : 0;
        }

        if (detail) *detail = @"FAIL-三条路都读不到";
        return -1;
    }
}

#pragma mark - 写

int HMSilentSet(int silent, NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";
        if (!HMSilentSharedController()) {
            if (detail) *detail = @"FAIL-no-class";
            return -2;
        }

        BOOL want = (silent != 0);

        // ① 真·静音 API 优先
        NSString *used = nil;
        int r = HMTrueSilentSet(silent, &used);
        HMLog(@"静音 真API %@ 返回=%d", used ?: @"(不存在)", r);
        if (r == 0) {
            usleep(200000);
            NSString *src = nil;
            int now = HMTrueSilentGet(&src);
            HMLog(@"静音 真API 回读=%@ -> %d", src ?: @"?", now);
            if (now == silent) {
                if (detail) *detail = [NSString stringWithFormat:@"%@ 回读%d", used, now];
                return 0;
            }
            // 读不回来也不算失败，继续往下试音量
        }

        // ② 兜底：铃声音量
        NSUserDefaults *def = [NSUserDefaults standardUserDefaults];
        float before = -1.0f;
        BOOL canRead = HMReadRingerVolume(&before);
        HMLog(@"静音 音量方案 读到铃声=%.3f canRead=%d", before, canRead ? 1 : 0);

        float target = 0.0f;
        if (want) {
            if (canRead && before > 0.02f) {
                [def setFloat:before forKey:kSavedVolKey];
                [def synchronize];
                HMLog(@"静音 记住原音量 %.3f", before);
            }
        } else {
            float saved = [def floatForKey:kSavedVolKey];
            if (saved <= 0.02f || saved > 1.0f) saved = 0.6f;
            target = saved;
        }

        NSString *vused = nil;
        BOOL ok = HMWriteRingerVolume(target, &vused);
        HMLog(@"静音 音量 %@ → %.3f 返回=%d", vused ?: @"(无方法)", target, ok ? 1 : 0);
        if (!ok) {
            if (detail) *detail = [NSString stringWithFormat:@"真API=%d，音量也写不动", r];
            return -4;
        }

        usleep(250000);
        float after = -1.0f;
        HMReadRingerVolume(&after);
        if (want && after > kSilentEps) {
            if (HMForceZero(NULL)) {
                usleep(250000);
                HMReadRingerVolume(&after);
                HMLog(@"静音 强制归零后铃声=%.3f", after);
            }
        }
        HMLog(@"静音 音量回读=%.3f", after);

        BOOL nowSilent = (after <= 0.02f);
        if (detail) {
            *detail = [NSString stringWithFormat:@"%@ → 铃声%.3f（原%.3f）",
                       vused ?: @"?", after, before];
        }
        return (nowSilent == want) ? 0 : -5;
    }
}

#pragma mark - 探针

NSString *HMSilentProbe(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        id svc = HMSilentSharedController();
        if (!svc) { [s appendString:@"no-inst"]; return s; }

        NSArray *cands = @[@"getSilentMode", @"getSilentMode:", @"getSilentMode:error:",
                           @"setSilentMode:", @"setSilentMode:error:",
                           @"setSilentMode:untilTime:", @"setSilentMode:untilTime:reason:",
                           @"setSilentMode:untilTime:reason:clientType:"];
        NSMutableString *flags = [NSMutableString string];
        for (NSString *nm in cands) {
            BOOL has = (class_getInstanceMethod(object_getClass(svc), NSSelectorFromString(nm)) != NULL);
            [flags appendFormat:@"%@=%d ", nm, has ? 1 : 0];
        }
        [s appendFormat:@"真API[%@] ", flags];

        NSString *src = nil;
        int t = HMTrueSilentGet(&src);
        [s appendFormat:@"trueGet=%d(%@) ", t, src ?: @"-"];

        long long raw = -999;
        int tone = HMToneSilentGet(&raw);
        [s appendFormat:@"tone=%d(raw=%lld) ", tone, raw];

        float v = -1.0f;
        BOOL ok = HMReadRingerVolume(&v);
        [s appendFormat:@"ringer=%.3f(ok=%d) ", v, ok ? 1 : 0];

        if (HMHas(svc, @selector(currentRouteHasVolumeControl), 0)) {
            BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(svc, @selector(currentRouteHasVolumeControl));
            [s appendFormat:@"routeVol=%d ", b ? 1 : 0];
        }
        return s;
    }
}

#pragma mark - 方法表全量（一次性把 50 个名字全打出来）

NSString *HMSilentQuickReport(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        Class c = NSClassFromString(kClsName);
        [s appendFormat:@"cls=%@ fw=%@ ", c ? @"1" : @"0", HMLoadClass() ?: @"nil"];
        if (!c) return s;

        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        [s appendFormat:@"n=%u |", n];
        if (ms) {
            for (unsigned int i = 0; i < n; i++) {
                [s appendFormat:@"%s ", sel_getName(method_getName(ms[i]))];
            }
            free(ms);
        }
        return s;
    }
}

#pragma mark - 诊断

NSString *HMSilentDiagnostics(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        [s appendFormat:@"uid=%d ", (int)getuid()];
        [s appendFormat:@"|probe %@ ", HMSilentProbe()];
        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|get=%d(%@)", v, d ?: @"-"];
        return s;
    }
}