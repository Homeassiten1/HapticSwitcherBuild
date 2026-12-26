//
//  HapticSilent.m  (v1)   —— 注入 SpringBoard 的静音组件
//
//  为什么要它：iOS 16.2 的 AVSystemController 里**没有**任何静音 API（App 侧已用完整方法表证明），
//  真正能改静音的只有 SpringBoard 内部：
//      [UIApplication sharedApplication].ringerControl  →  SBRingerControl
//      - setRingerMuted:withFeedback:reason:clientType:
//  （iOS 18.2 的 SBControlCenterSystemAgent.m 与控制中心 MuteModule 就是这么调的）
//
//  通信：App 写请求文件 → Darwin 通知 → 这里在主线程执行 → 写结果文件
//  加载时只注册通知，绝不调用任何系统类，最大限度避免 SpringBoard 启动崩溃。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <unistd.h>

#define kReqPath  @"/var/mobile/Library/Preferences/com.developlab.hapticswitcher.silentreq"
#define kStatPath @"/var/mobile/Library/Preferences/com.developlab.hapticswitcher.silentstatus"
#define kNotifyName CFSTR("com.developlab.hapticsw.silent")

static void HMSBWrite(NSString *s) {
    @try {
        [s writeToFile:kStatPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    } @catch (NSException *e) {}
}

static id HMSBRingerControl(NSMutableString *diag) {
    id app = nil;
    @try { app = [UIApplication sharedApplication]; } @catch (NSException *e) {}

    id rc = nil;
    if (app) {
        SEL s = NSSelectorFromString(@"ringerControl");
        if ([app respondsToSelector:s]) {
            @try {
                rc = ((id (*)(id, SEL))objc_msgSend)(app, s);
                if (rc) [diag appendString:@"via=app.ringerControl "];
            } @catch (NSException *e) {}
        }
        if (!rc) {
            @try {
                rc = [app valueForKey:@"ringerControl"];
                if (rc) [diag appendString:@"via=KVC "];
            } @catch (NSException *e) {}
        }
    }
    if (!rc) {
        Class c = NSClassFromString(@"SBRingerControl");
        if (c) {
            [diag appendString:@"cls=SBRingerControl "];
            if ([c respondsToSelector:@selector(sharedInstance)]) {
                @try {
                    rc = ((id (*)(id, SEL))objc_msgSend)((id)c, @selector(sharedInstance));
                    if (rc) [diag appendString:@"via=sharedInstance "];
                } @catch (NSException *e) {}
            }
        } else {
            [diag appendString:@"cls=nil "];
        }
    }
    return rc;
}

static int HMSBIsMuted(id rc) {
    if (rc && [rc respondsToSelector:@selector(isRingerMuted)]) {
        @try { return ((BOOL (*)(id, SEL))objc_msgSend)(rc, @selector(isRingerMuted)) ? 1 : 0; }
        @catch (NSException *e) { return -1; }
    }
    return -1;
}

static NSString *HMSBProbe(void) {
    NSMutableString *d = [NSMutableString string];
    id rc = HMSBRingerControl(d);
    [d appendFormat:@"rc=%d ", rc ? 1 : 0];
    [d appendFormat:@"has4=%d ", [rc respondsToSelector:@selector(setRingerMuted:withFeedback:reason:clientType:)] ? 1 : 0];
    [d appendFormat:@"has2=%d ", [rc respondsToSelector:@selector(setRingerMuted:reason:)] ? 1 : 0];
    [d appendFormat:@"has1=%d ", [rc respondsToSelector:@selector(setRingerMuted:)] ? 1 : 0];
    [d appendFormat:@"isMuted=%d ", HMSBIsMuted(rc)];
    return d;
}

static NSString *HMSBSet(BOOL want) {
    NSMutableString *d = [NSMutableString string];
    id rc = HMSBRingerControl(d);
    if (!rc) return [NSString stringWithFormat:@"FAIL-no-ringerControl %@", d];
    [d appendFormat:@"before=%d ", HMSBIsMuted(rc)];

    @try {
        if ([rc respondsToSelector:@selector(setRingerMuted:withFeedback:reason:clientType:)]) {
            ((void (*)(id, SEL, BOOL, BOOL, id, unsigned int))objc_msgSend)(rc,
                @selector(setRingerMuted:withFeedback:reason:clientType:), want, YES, @"HapticSwitcher", 2u);
            [d appendString:@"api=setRingerMuted:withFeedback:reason:clientType: "];
        } else if ([rc respondsToSelector:@selector(setRingerMuted:reason:)]) {
            ((void (*)(id, SEL, BOOL, id))objc_msgSend)(rc,
                @selector(setRingerMuted:reason:), want, @"HapticSwitcher");
            [d appendString:@"api=setRingerMuted:reason: "];
        } else if ([rc respondsToSelector:@selector(setRingerMuted:)]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(rc, @selector(setRingerMuted:), want);
            [d appendString:@"api=setRingerMuted: "];
        } else {
            return [NSString stringWithFormat:@"FAIL-no-setter %@", d];
        }
    } @catch (NSException *e) {
        return [NSString stringWithFormat:@"EXC-set %@ %@", e.reason, d];
    }

    usleep(150000);
    int now = HMSBIsMuted(rc);
    [d appendFormat:@"now=%d ", now];
    return [NSString stringWithFormat:@"ok=%d %@", (now == (want ? 1 : 0)) ? 1 : 0, d];
}

static void HMSBHandle(void) {
    @try {
        NSString *req = [NSString stringWithContentsOfFile:kReqPath encoding:NSUTF8StringEncoding error:NULL];
        req = [req stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (req.length == 0) return;

        NSArray *parts = [req componentsSeparatedByString:@"|"];
        NSString *cmd = parts.count > 0 ? parts[0] : req;
        NSString *token = parts.count > 1 ? parts[1] : @"-";

        NSString *result = nil;
        if ([cmd isEqualToString:@"probe"]) {
            result = HMSBProbe();
        } else {
            result = HMSBSet([cmd boolValue]);
        }
        HMSBWrite([NSString stringWithFormat:@"req=%@ ts=%.0f want=%@ %@",
                   token, [[NSDate date] timeIntervalSince1970], cmd, result]);
    } @catch (NSException *e) {
        HMSBWrite([NSString stringWithFormat:@"EXC-handle %@", e.reason]);
    }
}

static void HMSBNotifyCallback(CFNotificationCenterRef center, void *observer,
                               CFNotificationName name, const void *object,
                               CFDictionaryRef userInfo) {
    // ringerControl 必须在主线程用（SBControlCenterSystemAgent 里的断言写得很清楚）
    dispatch_async(dispatch_get_main_queue(), ^{ HMSBHandle(); });
}

__attribute__((constructor)) static void HMSBInit(void) {
    // 加载路径只做两件事：写一行"活着"，注册 Darwin 通知。绝不碰系统类。
    HMSBWrite(@"loaded v1 (ready)");
    @try {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                                        HMSBNotifyCallback, kNotifyName, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    } @catch (NSException *e) {}
}
