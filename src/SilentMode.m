//
//  SilentMode.m
//  静音 / 响铃 的读写。状态持有者是 mediaserverd，客户端入口是私有类 AVSystemController。
//  注意：这跟三个触感键不是一条路——触感是 SpringBoard 读偏好域，这里是真 API 打真守护进程。
//
//  为什么不用 NSInvocation：类方法签名要单独取，且 ARC 下把强引用变量地址交给 void* 会报错。
//  这里统一用 objc_msgSend + 运行时类型自省，调用前先核对参数个数与类型编码。
//

#import "SilentMode.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <string.h>

static NSString *const kClsName = @"AVSystemController";

#pragma mark - 找类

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

/// 取实例方法并核对显式参数个数，对不上返回 NULL（防止拿错签名调用导致崩溃）
static Method HMInstanceMethod(id obj, SEL sel, int explicitArgs) {
    if (!obj) return NULL;
    if (![obj respondsToSelector:sel]) return NULL;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NULL;
    if (method_getNumberOfArguments(m) != (unsigned)(2 + explicitArgs)) return NULL;
    return m;
}

static id HMSilentSharedController(void) {
    static id inst = nil;
    static BOOL tried = NO;
    if (tried) return inst;
    tried = YES;

    HMLoadClass();
    Class c = NSClassFromString(kClsName);
    if (!c) return nil;

    SEL s = @selector(sharedAVSystemController);
    if (!class_getClassMethod(c, s)) return nil;

    @try {
        inst = ((id (*)(id, SEL))objc_msgSend)((id)c, s);
    } @catch (NSException *e) {
        inst = nil;
    }
    return inst;
}

#pragma mark - 读

int HMSilentGet(NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";
        id svc = HMSilentSharedController();
        if (!svc) {
            if (detail) *detail = [NSString stringWithFormat:@"FAIL-no-class(load=%@)", HMLoadClass() ?: @"nil"];
            return -1;
        }

        // 变体 1：- (BOOL)getSilentMode / - (BOOL)silentMode（直接返回）
        for (NSString *name in @[@"getSilentMode", @"silentMode"]) {
            SEL sel = NSSelectorFromString(name);
            Method m = HMInstanceMethod(svc, sel, 0);
            if (!m) continue;

            char *rt = method_copyReturnType(m);
            BOOL isObj = (rt && rt[0] == '@');
            if (rt) free(rt);

            int val = -1;
            @try {
                if (isObj) {
                    id r = ((id (*)(id, SEL))objc_msgSend)(svc, sel);
                    if ([r isKindOfClass:[NSNumber class]]) val = [r boolValue] ? 1 : 0;
                } else {
                    val = ((BOOL (*)(id, SEL))objc_msgSend)(svc, sel) ? 1 : 0;
                }
            } @catch (NSException *e) {
                if (detail) *detail = [NSString stringWithFormat:@"FAIL-exception %@", e.reason];
                return -1;
            }
            if (val >= 0) {
                if (detail) *detail = name;
                return val;
            }
        }

        // 变体 2：- (BOOL)getSilentMode:(char *)out
        SEL sel2 = @selector(getSilentMode:);
        Method m2 = HMInstanceMethod(svc, sel2, 1);
        if (m2) {
            char *at = method_copyArgumentType(m2, 2);
            BOOL isPtr = (at && at[0] == '^');
            if (at) free(at);
            if (isPtr) {
                unsigned char buf = 0;
                void *p = &buf;
                @try {
                    ((BOOL (*)(id, SEL, void *))objc_msgSend)(svc, sel2, p);
                } @catch (NSException *e) {
                    if (detail) *detail = [NSString stringWithFormat:@"FAIL-exception %@", e.reason];
                    return -1;
                }
                if (detail) *detail = @"getSilentMode:(out)";
                return buf ? 1 : 0;
            }
        }

        if (detail) *detail = @"FAIL-no-getter";
        return -1;
    }
}

#pragma mark - 写

/// 调一次 set，按方法真实参数类型选调用方式；多余的 error: 出参传 NULL（Cocoa 约定允许）
static BOOL HMCallSet(id svc, SEL sel, Method m, BOOL want) {
    char *at = method_copyArgumentType(m, 2);
    BOOL argIsObj = (at && at[0] == '@');
    if (at) free(at);

    char *rt = method_copyReturnType(m);
    BOOL returnsVoid = (rt && rt[0] == 'v');
    if (rt) free(rt);

    if (argIsObj) {
        id n = @(want);
        if (returnsVoid) {
            ((void (*)(id, SEL, id, void *))objc_msgSend)(svc, sel, n, NULL);
            return YES;
        }
        return ((BOOL (*)(id, SEL, id, void *))objc_msgSend)(svc, sel, n, NULL) ? YES : NO;
    }
    if (returnsVoid) {
        ((void (*)(id, SEL, BOOL, void *))objc_msgSend)(svc, sel, want, NULL);
        return YES;
    }
    return ((BOOL (*)(id, SEL, BOOL, void *))objc_msgSend)(svc, sel, want, NULL) ? YES : NO;
}

static int HMCallSetter(id svc, BOOL want, NSString **used) {
    SEL selE = @selector(setSilentMode:error:);
    Method mE = HMInstanceMethod(svc, selE, 2);
    if (mE) {
        @try {
            BOOL ok = HMCallSet(svc, selE, mE, want);
            if (used) *used = @"setSilentMode:error:";
            return ok ? 0 : -4;
        } @catch (NSException *e) {
            if (used) *used = [NSString stringWithFormat:@"setSilentMode:error: 抛异常 %@", e.reason];
            return -4;
        }
    }

    SEL sel1 = @selector(setSilentMode:);
    Method m1 = HMInstanceMethod(svc, sel1, 1);
    if (m1) {
        @try {
            BOOL ok = HMCallSet(svc, sel1, m1, want);
            if (used) *used = @"setSilentMode:";
            return ok ? 0 : -4;
        } @catch (NSException *e) {
            if (used) *used = [NSString stringWithFormat:@"setSilentMode: 抛异常 %@", e.reason];
            return -4;
        }
    }

    if (used) *used = @"FAIL-no-setter";
    return -3;
}

int HMSilentSet(int silent, NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";

        id svc = HMSilentSharedController();
        if (!svc) {
            if (detail) *detail = @"FAIL-no-class";
            return -1;
        }

        BOOL want = silent ? YES : NO;
        NSString *used = nil;
        int r = HMCallSetter(svc, want, &used);
        if (r != 0) {
            if (detail) *detail = used ?: @"FAIL-call";
            return r;
        }

        // mediaserverd 是异步的，等一拍再回读
        usleep(150000);
        int now = HMSilentGet(NULL);
        if (now != silent) {
            usleep(120000);
            HMCallSetter(svc, want, &used);
            usleep(220000);
            now = HMSilentGet(NULL);
        }

        if (detail) *detail = [NSString stringWithFormat:@"%@ read=%d", used ?: @"?", now];
        return (now == silent) ? 0 : -5;
    }
}

#pragma mark - 诊断

NSString *HMSilentDiagnostics(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        NSString *fw = HMLoadClass();
        Class c = NSClassFromString(kClsName);
        [s appendFormat:@"cls=%@ fw=%@ ", c ? @"1" : @"0", fw ?: @"nil"];
        if (!c) return s;

        id svc = HMSilentSharedController();
        [s appendFormat:@"inst=%@ uid=%d ", svc ? @"1" : @"0", (int)getuid()];

        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        if (ms) {
            for (unsigned int i = 0; i < n; i++) {
                const char *nm = sel_getName(method_getName(ms[i]));
                if (!nm || !strstr(nm, "ilent")) continue;
                const char *enc = method_getTypeEncoding(ms[i]);
                [s appendFormat:@"|%s %s ", nm, enc ?: "?"];
            }
            free(ms);
        }

        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|get=%d(%@)", v, d ?: @"-"];
        return s;
    }
}