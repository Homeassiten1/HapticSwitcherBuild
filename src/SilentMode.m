//
//  SilentMode.m
//  静音 / 响铃 的读写。状态持有者是 mediaserverd，客户端入口是私有类 AVSystemController。
//  注意：这跟三个触感键完全不是一条路——触感是 SpringBoard 读偏好域，这里是真 API 打真守护进程。
//

#import "SilentMode.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <string.h>

static NSString *const kClsName = @"AVSystemController";

#pragma mark - 拿单例

static NSString *HMLoadClass(void) {
    // 返回：类所在框架（用于诊断）
    static NSString *loaded = nil;
    static BOOL tried = NO;
    if (tried) return loaded;
    tried = YES;

    if (NSClassFromString(kClsName)) { loaded = @"already"; return loaded; }

    const char *paths[] = {
        "/System/Library/PrivateFrameworks/Celestial.framework/Celestial",
        "/System/Library/PrivateFrameworks/AVFCore.framework/AVFCore",
        "/System/Library/Frameworks/AVFoundation.framework/AVFoundation",
        "/System/Library/PrivateFrameworks/MediaToolbox.framework/MediaToolbox",
    };
    for (int i = 0; i < (int)(sizeof(paths) / sizeof(paths[0])); i++) {
        void *h = dlopen(paths[i], RTLD_LAZY | RTLD_GLOBAL);
        if (h && NSClassFromString(kClsName)) {
            loaded = [NSString stringWithUTF8String:paths[i]];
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

    SEL s = @selector(sharedAVSystemController);
    if (![c respondsToSelector:s]) return nil;

    @try {
        NSMethodSignature *sig = [c methodSignatureForSelector:s];
        if (!sig || sig.numberOfArguments != 2) return nil;
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        [inv setTarget:c];
        [inv setSelector:s];
        [inv invoke];
        const char *rt = sig.methodReturnType;
        if (rt && rt[0] == '@') {
            __unsafe_unretained id r = nil;
            [inv getReturnValue:&r];
            inst = r;
        }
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

        // 变体 1：- (BOOL)getSilentMode   （直接返回）
        for (NSString *name in @[@"getSilentMode", @"silentMode"]) {
            SEL sel = NSSelectorFromString(name);
            if (![svc respondsToSelector:sel]) continue;
            NSMethodSignature *sig = [svc methodSignatureForSelector:sel];
            if (!sig || sig.numberOfArguments != 2) continue;

            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setTarget:svc];
            [inv setSelector:sel];
            @try { [inv invoke]; } @catch (NSException *e) {
                if (detail) *detail = [NSString stringWithFormat:@"FAIL-exception(%@)", e.reason];
                return -1;
            }

            const char *rt = sig.methodReturnType;
            int val = -1;
            if (rt && rt[0] == '@') {
                __unsafe_unretained id r = nil;
                [inv getReturnValue:&r];
                if ([r isKindOfClass:[NSNumber class]]) val = [r boolValue] ? 1 : 0;
            } else if (rt) {
                unsigned char b = 0;
                [inv getReturnValue:&b];
                val = b ? 1 : 0;
            }
            if (val >= 0) {
                if (detail) *detail = [NSString stringWithFormat:@"%@", name];
                return val;
            }
        }

        // 变体 2：- (BOOL)getSilentMode:(char *)out
        SEL sel2 = @selector(getSilentMode:);
        if ([svc respondsToSelector:sel2]) {
            NSMethodSignature *sig = [svc methodSignatureForSelector:sel2];
            if (sig && sig.numberOfArguments == 3) {
                const char *at = [sig getArgumentTypeAtIndex:2];
                if (at && at[0] == '^') {
                    unsigned char buf = 0;
                    void *p = &buf;
                    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                    [inv setTarget:svc];
                    [inv setSelector:sel2];
                    [inv setArgument:&p atIndex:2];
                    @try { [inv invoke]; } @catch (NSException *e) {
                        if (detail) *detail = [NSString stringWithFormat:@"FAIL-exception(%@)", e.reason];
                        return -1;
                    }
                    if (detail) *detail = @"getSilentMode:(out)";
                    return buf ? 1 : 0;
                }
            }
        }

        if (detail) *detail = @"FAIL-no-getter";
        return -1;
    }
}

#pragma mark - 写

static int HMCallSetter(id svc, int silent, NSString **detail) {
    BOOL want = silent ? YES : NO;

    // 优先：- (BOOL)setSilentMode:(BOOL)silent error:(id *)error
    SEL selE = @selector(setSilentMode:error:);
    if ([svc respondsToSelector:selE]) {
        NSMethodSignature *sig = [svc methodSignatureForSelector:selE];
        if (sig && sig.numberOfArguments == 4) {
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setTarget:svc];
            [inv setSelector:selE];

            const char *a2 = [sig getArgumentTypeAtIndex:2];
            if (a2 && a2[0] == '@') {
                __unsafe_unretained id n = @(want);
                [inv setArgument:&n atIndex:2];
            } else {
                [inv setArgument:&want atIndex:2];
            }

            // 用 void* 槽接错误出参：不参与 ARC，谁也不用读
            void *errSlot = NULL;
            [inv setArgument:&errSlot atIndex:3];

            @try { [inv invoke]; } @catch (NSException *e) {
                if (detail) *detail = [NSString stringWithFormat:@"setSilentMode:error: 抛异常 %@", e.reason];
                return -4;
            }

            const char *rt = sig.methodReturnType;
            BOOL ok = YES;
            if (rt && rt[0] != 'v') {
                unsigned char b = 0;
                [inv getReturnValue:&b];
                ok = b ? YES : NO;
            }
            if (!ok) {
                if (detail) *detail = @"setSilentMode:error: 返回NO";
                return -4;
            }
            if (detail) *detail = @"setSilentMode:error:";
            return 0;
        }
    }

    // 备选：- (BOOL)setSilentMode:(BOOL)silent
    SEL sel = @selector(setSilentMode:);
    if ([svc respondsToSelector:sel]) {
        NSMethodSignature *sig = [svc methodSignatureForSelector:sel];
        if (!sig || sig.numberOfArguments != 3) {
            if (detail) *detail = @"setSilentMode: 参数数量异常";
            return -3;
        }
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        [inv setTarget:svc];
        [inv setSelector:sel];

        const char *a2 = [sig getArgumentTypeAtIndex:2];
        if (a2 && a2[0] == '@') {
            __unsafe_unretained id n = @(want);
            [inv setArgument:&n atIndex:2];
        } else {
            [inv setArgument:&want atIndex:2];
        }

        @try { [inv invoke]; } @catch (NSException *e) {
            if (detail) *detail = [NSString stringWithFormat:@"setSilentMode: 抛异常 %@", e.reason];
            return -4;
        }

        const char *rt = sig.methodReturnType;
        BOOL ok = YES;
        if (rt && rt[0] != 'v') {
            unsigned char b = 0;
            [inv getReturnValue:&b];
            ok = b ? YES : NO;
        }
        if (!ok) {
            if (detail) *detail = @"setSilentMode: 返回NO";
            return -4;
        }
        if (detail) *detail = @"setSilentMode:";
        return 0;
    }

    if (detail) *detail = @"FAIL-no-setter";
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

        NSString *call = nil;
        int r = HMCallSetter(svc, silent, &call);
        if (r != 0) {
            if (detail) *detail = call ?: @"FAIL-call";
            return (r == -3) ? -3 : -4;
        }

        // 等 XPC 落定再回读（mediaserverd 是异步的）
        usleep(150000);
        int now = HMSilentGet(NULL);

        if (now != silent) {
            // 再来一次，有些时候第一次会被服务端丢掉
            usleep(120000);
            HMCallSetter(svc, silent, &call);
            usleep(220000);
            now = HMSilentGet(NULL);
        }

        if (now != silent) {
            if (detail) *detail = [NSString stringWithFormat:@"%@ read=%d", call ?: @"?", now];
            return -5;
        }
        if (detail) *detail = [NSString stringWithFormat:@"%@ read=%d", call ?: @"?", now];
        return 0;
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
        [s appendFormat:@"inst=%@ ", svc ? @"1" : @"0"];

        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        if (ms) {
            for (unsigned int i = 0; i < n; i++) {
                const char *nm = sel_getName(method_getName(ms[i]));
                if (!nm || !strstr(nm, "ilent")) continue;
                [s appendFormat:@"|%s %s ", nm, method_getTypeEncoding(ms[i]) ?: "?"];
            }
            free(ms);
        }

        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|get=%d(%@) uid=%d", v, d ?: @"-", (int)getuid()];
        return s;
    }
}