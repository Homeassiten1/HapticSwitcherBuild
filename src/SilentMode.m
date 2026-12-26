//
//  SilentMode.m  (v4.4)
//  静音 / 响铃。
//
//  真机铁证链：
//   v4.2  日志 n=50 —— iOS 16.2 的 AVSystemController 方法表里根本没有
//         getSilentMode / setSilentMode: / setSilentMode:error:（全 0）；
//         对未知选择器调 -methodSignatureForSelector: 会硬崩 → 4.2 闪退。
//   v4.3  加了方法表门禁，不崩了，但 attributeForKey:@"SilentMode" 读出来是 nil
//         → setAttribute 那条路也没法用（4.3 日志：静音 探针 attr=nil catMuted=0 routeVol=1）。
//
//  v4.4 的结论：16.2 上没有「静音标志」的可写 API。
//  但方法表里有 **音量** 这一套，而且是真的：
//         getVolume:forCategory:      (float* out, NSString* category)
//         setVolumeTo:forCategory:    (float, NSString* category)
//         changeVolumeBy:forCategory: (float, NSString* category)
//  静音拨片在系统内部关掉的就是「铃声/提醒音量」，所以这里把「静音模式」实现为
//  **铃声类别(Ringtone)音量 = 0**：来电、通知立刻不响，等效于拨片静音；
//  关闭时恢复成静音前的音量（存在 NSUserDefaults 里）。
//
//  和真静音标志的差别（必须让用户知道）：
//   1. 拨动物理拨片时，本开关不会跟着变（读的是音量，不是拨片位置）；
//   2. 用户按音量键调大音量后，铃声音量就不再是 0，本开关会显示"响铃"。
//  好处是：状态可读可回读、不闪退、能被快捷指令在后台调用。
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
/// 静音拨片在系统里控制的就是这个音量类别
static NSString *const kRingerCategory = @"Ringtone";
static NSString *const kSavedVolKey = @"HMSavedRingerVolume";
/// 小于这个值就算"静音"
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
        "/System/Library/PrivateFrameworks/AVFCore.framework/AVFCore",
        "/System/Library/Frameworks/AVFoundation.framework/AVFoundation",
        "/System/Library/PrivateFrameworks/MediaToolbox.framework/MediaToolbox",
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
    if (!obj) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NO;
    if (explicitArgs >= 0 && method_getNumberOfArguments(m) != (unsigned)(2 + explicitArgs)) return NO;
    return YES;
}

static void HMLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [[HapticPrefs shared] appendLog:s];
}

#pragma mark - 铃声音量（唯一真实可用的入口）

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
        NSString *mode = nil;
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

/// 有些版本会把音量钳到最小一格，钳住了就用 changeVolumeBy: 再减一次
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
        id svc = HMSilentSharedController();
        if (!svc) {
            if (detail) *detail = [NSString stringWithFormat:@"FAIL-no-class(%@)", HMLoadClass() ?: @"nil"];
            return -1;
        }
        float v = -1.0f;
        if (!HMReadRingerVolume(&v)) {
            if (detail) *detail = @"FAIL-读不到铃声音量";
            return -1;
        }
        int st = (v <= kSilentEps) ? 1 : 0;
        if (detail) *detail = [NSString stringWithFormat:@"铃声=%.3f", v];
        return st;
    }
}

#pragma mark - 写

int HMSilentSet(int silent, NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";

        id svc = HMSilentSharedController();
        if (!svc) {
            if (detail) *detail = @"FAIL-no-class";
            return -2;
        }

        NSUserDefaults *def = [NSUserDefaults standardUserDefaults];

        float before = -1.0f;
        BOOL canRead = HMReadRingerVolume(&before);
        HMLog(@"静音 步骤1 读到铃声=%.3f canRead=%d", before, canRead ? 1 : 0);

        float target = 0.0f;
        if (silent) {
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

        NSString *used = nil;
        BOOL ok = HMWriteRingerVolume(target, &used);
        HMLog(@"静音 步骤2 %@ → %.3f 返回=%d", used ?: @"(无方法)", target, ok ? 1 : 0);
        if (!ok) {
            if (detail) *detail = [NSString stringWithFormat:@"写入失败(%@)", used ?: @"无方法"];
            return -4;
        }

        usleep(250000);
        float after = -1.0f;
        HMReadRingerVolume(&after);
        HMLog(@"静音 步骤3 回读铃声=%.3f", after);

        // 被钳到最小一格时再压一次
        if (silent && after > kSilentEps) {
            if (HMForceZero(NULL)) {
                usleep(250000);
                HMReadRingerVolume(&after);
                HMLog(@"静音 步骤4 强制归零后铃声=%.3f", after);
            }
        }

        BOOL nowSilent = (after <= 0.02f);
        if (detail) {
            *detail = [NSString stringWithFormat:@"%@ → 铃声%.3f（原%.3f）",
                       used ?: @"?", after, before];
        }
        return (nowSilent == (silent != 0)) ? 0 : -5;
    }
}

#pragma mark - 探针

NSString *HMSilentProbe(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        id svc = HMSilentSharedController();
        if (!svc) { [s appendString:@"no-inst"]; return s; }

        float v = -1.0f;
        BOOL ok = HMReadRingerVolume(&v);
        [s appendFormat:@"ringer=%.3f(ok=%d) ", v, ok ? 1 : 0];

        SEL seth = @selector(setVolumeTo:forCategory:);
        [s appendFormat:@"setVol=%d ", HMHas(svc, seth, 2) ? 1 : 0];
        SEL chg = @selector(changeVolumeBy:forCategory:);
        [s appendFormat:@"chgVol=%d ", HMHas(svc, chg, 2) ? 1 : 0];

        if (HMHas(svc, @selector(currentRouteHasVolumeControl), 0)) {
            BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(svc, @selector(currentRouteHasVolumeControl));
            [s appendFormat:@"routeVol=%d ", b ? 1 : 0];
        }
        return s;
    }
}

#pragma mark - 体检（不发 XPC）

NSString *HMSilentQuickReport(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        Class c = NSClassFromString(kClsName);
        [s appendFormat:@"cls=%@ ", c ? @"1" : @"0"];
        if (!c) return s;

        NSArray *sels = @[@"getVolume:forCategory:", @"setVolumeTo:forCategory:",
                          @"changeVolumeBy:forCategory:", @"attributeForKey:",
                          @"getSilentMode", @"setSilentMode:", @"setSilentMode:error:"];
        for (NSString *nm in sels) {
            BOOL has = (class_getInstanceMethod(c, NSSelectorFromString(nm)) != NULL);
            [s appendFormat:@"%@=%d ", nm, has ? 1 : 0];
        }
        return s;
    }
}

#pragma mark - 诊断（含一次读）

NSString *HMSilentDiagnostics(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString stringWithString:HMSilentQuickReport()];
        [s appendFormat:@"|uid=%d ", (int)getuid()];
        [s appendFormat:@"|probe %@ ", HMSilentProbe()];
        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|get=%d(%@)", v, d ?: @"-"];
        return s;
    }
}