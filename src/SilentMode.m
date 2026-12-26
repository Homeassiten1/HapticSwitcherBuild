//
//  SilentMode.m
//  静音 / 响铃 的读写。状态持有者是 mediaserverd，客户端入口是私有类 AVSystemController。
//
//  v4.1 改动（v4.0 真机报 FAIL-no-setter）：
//  不再用 respondsToSelector 之类的方法表判定，改成 **拿方法签名再 NSInvocation**。
//  原因：AVSystemController 是 XPC 客户端，很多方法不在方法表里、靠 -forwardInvocation:
//  转发，respondsToSelector: 会返回 NO，但真调用是通的。
//  诊断里把「在方法表里 / responds / 有签名」三个维度都打出来，一眼能看出是哪种情况。
//

#import "SilentMode.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <string.h>
#import <ctype.h>

static NSString *const kClsName = @"AVSystemController";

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

    @try {
        inst = ((id (*)(id, SEL))objc_msgSend)((id)c, @selector(sharedAVSystemController));
    } @catch (NSException *e) {
        inst = nil;
    }
    return inst;
}

/// 取方法签名：方法表里有就直接给；没有也问一次（转发型对象同样能给出签名）
static NSMethodSignature *HMSignature(id obj, SEL sel) {
    if (!obj) return nil;
    @try {
        NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
        return sig;
    } @catch (NSException *e) {
        return nil;
    }
}

#pragma mark - 读

static int HMInvokeGet(id obj, SEL sel, NSString **why) {
    NSMethodSignature *sig = HMSignature(obj, sel);
    if (!sig) {
        if (why) *why = @"nosig";
        return -1;
    }
    NSUInteger n = sig.numberOfArguments;
    if (n < 2) {
        if (why) *why = @"badargs";
        return -1;
    }

    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    [inv setTarget:obj];
    [inv setSelector:sel];

    unsigned char outByte = 0;
    void *outPtr = &outByte;
    if (n >= 3) {
        [inv setArgument:&outPtr atIndex:2];
    }

    @try {
        [inv invoke];
    } @catch (NSException *e) {
        if (why) *why = [NSString stringWithFormat:@"exc:%@", e.reason];
        return -1;
    }

    if (n >= 3) {
        if (why) *why = @"out";
        return outByte ? 1 : 0;
    }

    const char *rt = sig.methodReturnType;
    if (rt && rt[0] == '@') {
        __unsafe_unretained id r = nil;
        [inv getReturnValue:&r];
        if ([r isKindOfClass:[NSNumber class]]) {
            if (why) *why = @"num";
            return [r boolValue] ? 1 : 0;
        }
        if (why) *why = @"nilret";
        return -1;
    }

    unsigned char b = 0;
    [inv getReturnValue:&b];
    if (why) *why = @"bool";
    return b ? 1 : 0;
}

int HMSilentGet(NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";
        id svc = HMSilentSharedController();
        if (!svc) {
            if (detail) *detail = [NSString stringWithFormat:@"FAIL-no-class(%@)", HMLoadClass() ?: @"nil"];
            return -1;
        }

        NSString *kw = nil;
        int v = HMInvokeGet(svc, @selector(getSilentMode), &kw);
        if (v >= 0) { if (detail) *detail = [NSString stringWithFormat:@"getSilentMode/%@", kw ?: @"-"]; return v; }

        v = HMInvokeGet(svc, @selector(silentMode), &kw);
        if (v >= 0) { if (detail) *detail = [NSString stringWithFormat:@"silentMode/%@", kw ?: @"-"]; return v; }

        v = HMInvokeGet(svc, @selector(getSilentMode:), &kw);
        if (v >= 0) { if (detail) *detail = [NSString stringWithFormat:@"getSilentMode(:)/%@", kw ?: @"-"]; return v; }

        if (detail) *detail = [NSString stringWithFormat:@"FAIL-no-getter(%@)", kw ?: @"-"];
        return -1;
    }
}

#pragma mark - 写

static int HMInvokeSet(id obj, SEL sel, BOOL want, NSString **why) {
    NSMethodSignature *sig = HMSignature(obj, sel);
    if (!sig) {
        if (why) *why = @"nosig";
        return -3;
    }
    NSUInteger n = sig.numberOfArguments;
    if (n < 3) {
        if (why) *why = @"badargs";
        return -3;
    }

    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    [inv setTarget:obj];
    [inv setSelector:sel];

    const char *at = [sig getArgumentTypeAtIndex:2];
    if (at && at[0] == '@') {
        __unsafe_unretained id num = @(want);
        [inv setArgument:&num atIndex:2];
    } else {
        [inv setArgument:&want atIndex:2];
    }
    if (n >= 4) {
        void *errSlot = NULL;   // error 出参给 NULL，Cocoa 约定允许
        [inv setArgument:&errSlot atIndex:3];
    }

    @try {
        [inv invoke];
    } @catch (NSException *e) {
        if (why) *why = [NSString stringWithFormat:@"exc:%@", e.reason];
        return -4;
    }

    const char *rt = sig.methodReturnType;
    if (!rt || rt[0] == 'v') {
        if (why) *why = @"void";
        return 0;
    }
    unsigned char b = 0;
    [inv getReturnValue:&b];
    if (why) *why = (b ? @"ret1" : @"ret0");
    return b ? 0 : -4;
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
        NSString *kw = nil;
        NSString *used = nil;

        int r = HMInvokeSet(svc, @selector(setSilentMode:error:), want, &kw);
        if (r == -3) {
            r = HMInvokeSet(svc, @selector(setSilentMode:), want, &kw);
            if (r != -3) used = @"setSilentMode:";
        } else {
            used = @"setSilentMode:error:";
        }

        if (used == nil) {
            if (detail) *detail = [NSString stringWithFormat:@"FAIL-no-setter(%@)", kw ?: @"-"];
            return -3;
        }
        if (r != 0) {
            if (detail) *detail = [NSString stringWithFormat:@"%@ %@", used, kw ?: @"-"];
            return -4;
        }

        // mediaserverd 是异步的，等一拍再回读
        usleep(150000);
        int now = HMSilentGet(NULL);
        if (now != silent) {
            usleep(120000);
            HMInvokeSet(svc, NSSelectorFromString(used), want, &kw);
            usleep(220000);
            now = HMSilentGet(NULL);
        }

        if (detail) *detail = [NSString stringWithFormat:@"%@ %@ read=%d", used, kw ?: @"-", now];
        return (now == silent) ? 0 : -5;
    }
}

#pragma mark - 快速体检（不发 XPC）

static BOOL HMNameHit(const char *nm);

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

#pragma mark - 诊断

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
        [s appendFormat:@"n=%u ", n];

        // 候选选择器：方法表里有没有 / responds / 有没有签名（转发型对象特征是 tbl=0 rs=0 sig=1）
        NSArray *sels = @[@"getSilentMode", @"silentMode", @"getSilentMode:",
                          @"setSilentMode:", @"setSilentMode:error:"];
        for (NSString *nm in sels) {
            SEL sel = NSSelectorFromString(nm);
            BOOL inTable = (class_getInstanceMethod(c, sel) != NULL);
            BOOL rs = NO;
            @try { rs = [svc respondsToSelector:sel]; } @catch (NSException *e) { rs = NO; }
            NSMethodSignature *sig = HMSignature(svc, sel);
            [s appendFormat:@"|%@ t=%d r=%d s=%d", nm, inTable, rs, sig ? 1 : 0];
            [s appendString:@" "];
        }

        // 方法表里跟音量/振铃/静音相关的一股脑列出来
        if (ms) {
            int shown = 0;
            for (unsigned int i = 0; i < n; i++) {
                const char *nm = sel_getName(method_getName(ms[i]));
                if (!HMNameHit(nm)) continue;
                const char *enc = method_getTypeEncoding(ms[i]);
                [s appendFormat:@"|%s %s ", nm, enc ?: "?"];
                if (++shown > 40) break;
            }
            free(ms);
        }

        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|get=%d(%@)", v, d ?: @"-"];
        return s;
    }
}