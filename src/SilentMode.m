//
//  SilentMode.m  (v4.3)
//  静音 / 响铃。
//
//  v4.2 真机日志铁证：iOS 16.2 的 AVSystemController 方法表只有 50 个方法，
//  全是音量 / 路由（changeVolume / setVolumeTo / pickableRoutes…），
//  **完全没有 getSilentMode / setSilentMode: 这一套**。
//  而且对它调 -methodSignatureForSelector: 会直接崩（不是抛异常，是崩），
//  所以 v4.2 一点开关就闪退。
//
//  v4.3 原则：
//  1. 任何调用前先查方法表（class_getInstanceMethod），不在表里就绝不调用；
//  2. 不使用 NSInvocation / methodSignatureForSelector；
//  3. 只调用方法表里确实存在的那几个（attributeForKey: / setAttribute:forKey:error: /
//     getActiveCategoryMuted: 等），用来试探静音状态到底挂在哪个入口。
//

#import "SilentMode.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <string.h>
#import <ctype.h>

static NSString *const kClsName = @"AVSystemController";
// 探针读到的属性值缓存：只有 attributeForKey:@"SilentMode" 真的返回东西，才允许走 setAttribute 这条路
static BOOL HMSilentAttrUsable = NO;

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

/// 方法表门禁：只有真的实现了这个方法才返回 YES
static BOOL HMHas(id obj, SEL sel, int explicitArgs) {
    if (!obj) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NO;
    if (explicitArgs >= 0 && method_getNumberOfArguments(m) != (unsigned)(2 + explicitArgs)) return NO;
    return YES;
}

static NSString *HMDescribe(id v) {
    if (!v) return @"nil";
    if ([v isKindOfClass:[NSNumber class]]) return [NSString stringWithFormat:@"num(%@)", v];
    if ([v isKindOfClass:[NSString class]]) return (NSString *)v;
    return NSStringFromClass([v class]);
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

        // 1) 老 API（16.2 上没有，方法表门禁会挡掉）
        if (HMHas(svc, @selector(getSilentMode), 0)) {
            BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(svc, @selector(getSilentMode));
            if (detail) *detail = @"getSilentMode";
            return b ? 1 : 0;
        }

        // 2) attributeForKey:@"SilentMode"
        if (HMHas(svc, @selector(attributeForKey:), 1)) {
            id v = ((id (*)(id, SEL, id))objc_msgSend)(svc, @selector(attributeForKey:), @"SilentMode");
            HMSilentAttrUsable = (v != nil);
            if ([v isKindOfClass:[NSNumber class]]) {
                if (detail) *detail = [NSString stringWithFormat:@"attr(%@)", v];
                return [v boolValue] ? 1 : 0;
            }
            if ([v isKindOfClass:[NSString class]]) {
                if (detail) *detail = [NSString stringWithFormat:@"attr(%@)", v];
                return ([v boolValue] || [v isEqualToString:@"1"] || [v isEqualToString:@"YES"]) ? 1 : 0;
            }
        }

        // 3) 兜底：读一下当前 category 的 muted 值，仅用于看它跟物理拨片是否有联动
        if (HMHas(svc, @selector(getActiveCategoryMuted:), 1)) {
            unsigned char out = 0;
            int big[8] = {0};
            void *p = big;
            ((BOOL (*)(id, SEL, void *))objc_msgSend)(svc, @selector(getActiveCategoryMuted:), p);
            out = ((unsigned char *)big)[0];
            if (detail) *detail = [NSString stringWithFormat:@"catMuted=%d", out];
            return -1;   // 只记录，不当静音状态用
        }

        if (detail) *detail = @"FAIL-no-getter";
        return -1;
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

        BOOL want = silent ? YES : NO;
        NSString *used = nil;

        // 1) 老 API
        if (HMHas(svc, @selector(setSilentMode:error:), 2)) {
            int slot[8] = {0};
            void *p = slot;
            BOOL ok = ((BOOL (*)(id, SEL, BOOL, void *))objc_msgSend)(svc, @selector(setSilentMode:error:), want, p);
            used = @"setSilentMode:error:";
            if (!ok) { if (detail) *detail = @"setSilentMode:error: 返回NO"; return -4; }
        } else if (HMHas(svc, @selector(setSilentMode:), 1)) {
            BOOL ok = ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(svc, @selector(setSilentMode:), want);
            used = @"setSilentMode:";
            if (!ok) { if (detail) *detail = @"setSilentMode: 返回NO"; return -4; }
        } else if (HMHas(svc, @selector(setAttribute:forKey:error:), 3)) {
            // 只有读的时候 attributeForKey:@"SilentMode" 真给过值，才敢写
            if (!HMSilentAttrUsable) {
                HMSilentGet(NULL);   // 先探一次，确认可用
            }
            if (!HMSilentAttrUsable) {
                if (detail) *detail = @"FAIL-no-setter(无 setSilentMode，attr 也不可用)";
                return -3;
            }
            int slot[8] = {0};
            void *p = slot;
            __unsafe_unretained id num = @(want);
            BOOL ok = ((BOOL (*)(id, SEL, id, id, void *))objc_msgSend)(svc,
                                                                      @selector(setAttribute:forKey:error:),
                                                                      num, @"SilentMode", p);
            used = @"setAttribute:SilentMode";
            if (!ok) { if (detail) *detail = @"setAttribute 返回NO"; return -4; }
        } else {
            if (detail) *detail = @"FAIL-no-setter";
            return -3;
        }

        usleep(150000);
        int now = HMSilentGet(NULL);
        if (detail) *detail = [NSString stringWithFormat:@"%@ read=%d", used ?: @"?", now];
        return (now == silent) ? 0 : -5;
    }
}

#pragma mark - 探针

NSString *HMSilentProbe(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        id svc = HMSilentSharedController();
        if (!svc) { [s appendString:@"no-inst"]; return s; }

        if (HMHas(svc, @selector(attributeForKey:), 1)) {
            id v = ((id (*)(id, SEL, id))objc_msgSend)(svc, @selector(attributeForKey:), @"SilentMode");
            HMSilentAttrUsable = (v != nil);
            [s appendFormat:@"attr=%@ ", HMDescribe(v)];
        } else {
            [s appendString:@"attr=noMethod "];
        }

        if (HMHas(svc, @selector(getActiveCategoryMuted:), 1)) {
            int big[8] = {0};
            void *p = big;
            ((BOOL (*)(id, SEL, void *))objc_msgSend)(svc, @selector(getActiveCategoryMuted:), p);
            [s appendFormat:@"catMuted=%d ", ((unsigned char *)big)[0]];
        }

        if (HMHas(svc, @selector(currentRouteHasVolumeControl), 0)) {
            BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(svc, @selector(currentRouteHasVolumeControl));
            [s appendFormat:@"routeVol=%d ", b ? 1 : 0];
        }

        return s;
    }
}

#pragma mark - 体检（不发 XPC）

static BOOL HMNameHit(const char *nm) {
    if (!nm) return NO;
    const char *keys[] = {"ilent", "ute", "inger", "ing", "apt", "ibrat", "udio", "olum"};
    char low[256];
    size_t i = 0;
    for (; nm[i] && i < sizeof(low) - 1; i++) low[i] = (char)tolower(nm[i]);
    low[i] = 0;
    for (int k = 0; k < (int)(sizeof(keys) / sizeof(keys[0])); k++) {
        if (strstr(low, keys[k])) return YES;
    }
    return NO;
}

NSString *HMSilentQuickReport(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        NSString *fw = HMLoadClass();
        Class c = NSClassFromString(kClsName);
        [s appendFormat:@"cls=%@ fw=%@ ", c ? @"1" : @"0", fw ?: @"nil"];
        if (!c) return s;

        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        [s appendFormat:@"n=%u ", n];

        // 五个候选在不在方法表里，一眼可见
        NSArray *sels = @[@"getSilentMode", @"silentMode", @"setSilentMode:",
                          @"setSilentMode:error:", @"attributeForKey:",
                          @"setAttribute:forKey:error:", @"getActiveCategoryMuted:"];
        for (NSString *nm in sels) {
            BOOL has = (class_getInstanceMethod(c, NSSelectorFromString(nm)) != NULL);
            [s appendFormat:@"%@=%d ", nm, has ? 1 : 0];
        }

        if (ms) {
            int shown = 0;
            for (unsigned int i = 0; i < n && shown < 40; i++) {
                const char *nm = sel_getName(method_getName(ms[i]));
                if (!HMNameHit(nm)) continue;
                [s appendFormat:@"|%s ", nm];
                shown++;
            }
            free(ms);
        }
        return s;
    }
}

#pragma mark - 诊断（含一次读）

NSString *HMSilentDiagnostics(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString stringWithString:HMSilentQuickReport()];
        [s appendFormat:@"|uid=%d ", (int)getuid()];
        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|probe %@ ", HMSilentProbe()];
        [s appendFormat:@"|get=%d(%@)", v, d ?: @"-"];
        return s;
    }
}
