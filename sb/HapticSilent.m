//
//  HapticSilent.m  (v3)   —— 注入 SpringBoard 的静音组件
//
//  真实调用链（从 iOS 18.2 还原代码静态确认，已完整对上）：
//      控制中心静音按钮  CCUIMuteModule -setSelected:
//        → [SBControlCenterSystemAgent setRingerMuted:reason:]
//          → [(SBApp) ringerControl]                      ← SBRingerControl
//            → -setRingerMuted:withFeedback:reason:clientType:
//              → [AVSystemController setSilentMode:untilTime:reason:clientType:]
//  所以只要在 SpringBoard 进程里拿到 ringerControl 就能真静音，App 进程拿不到。
//
//  v3 相对 v2 的改动：
//  1) 补 Flipswitch 验证过的取法 [[SBMainWorkspace sharedInstance] ringerControl]
//     （顺序：app.ringerControl → app KVC → SBMainWorkspace.ringerControl →
//      SBRingerControl.sharedInstance → SBMediaController）
//  2) 四级 setter 全都不存在时，最后一手 KVC 写 ringerMuted / setValue:forKey:
//  3) 方法名摘要放宽到 Ringer/Ring/Mute/Muted/Silent，最多 24 条
//
//  通信：App 写请求文件 → Darwin 通知 → 主线程执行 → 写结果文件
//  加载时只注册通知，绝不调用任何系统类，避免 SpringBoard 启动崩溃。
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

// 只在第一次命中的时候记录来源，避免诊断串太长
static void HMNote(NSMutableString *diag, NSString *s) {
    if ([diag rangeOfString:s].location == NSNotFound) [diag appendString:s];
}

static id HMSBCall0(id obj, NSString *sel) {
    if (!obj) return nil;
    SEL s = NSSelectorFromString(sel);
    if (![obj respondsToSelector:s]) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(obj, s); } @catch (NSException *e) { return nil; }
}

static id HMSBRingerControl(NSMutableString *diag) {
    id app = nil;
    @try { app = [UIApplication sharedApplication]; } @catch (NSException *e) {}

    id rc = nil;
    if (app) {
        if ([app respondsToSelector:NSSelectorFromString(@"ringerControl")]) {
            rc = HMSBCall0(app, @"ringerControl");
            if (rc) HMNote(diag, @"via=app.ringerControl ");
        }
        if (!rc) {
            @try {
                rc = [app valueForKey:@"ringerControl"];
                if (rc) HMNote(diag, @"via=KVC ");
            } @catch (NSException *e) {}
        }
    }
    if (!rc) {
        // Flipswitch 在 iOS 11+ 用的取法：[[SBMainWorkspace sharedInstance] ringerControl]
        id ws = HMSBCall0((id)NSClassFromString(@"SBMainWorkspace"), @"sharedInstance");
        if (ws) {
            rc = HMSBCall0(ws, @"ringerControl");
            if (rc) HMNote(diag, @"via=SBMainWorkspace.ringerControl ");
        }
    }
    if (!rc) {
        Class c = NSClassFromString(@"SBRingerControl");
        if (c) {
            HMNote(diag, @"via=SBRingerControl.sharedInstance ");
            rc = HMSBCall0((id)c, @"sharedInstance");
        } else {
            HMNote(diag, @"cls=nil ");
        }
    }
    return rc;
}

static int HMSBIsMutedOf(id obj) {
    if (obj && [obj respondsToSelector:@selector(isRingerMuted)]) {
        @try { return ((BOOL (*)(id, SEL))objc_msgSend)(obj, @selector(isRingerMuted)) ? 1 : 0; }
        @catch (NSException *e) { return -1; }
    }
    return -1;
}

// 把对象上跟"静音"相关的方法名抓出来（一次拿全，省得下个版本再猜）
static NSString *HMSBMethodDigest(id obj) {
    if (!obj) return @"-";
    NSMutableArray *hit = [NSMutableArray array];
    @try {
        Class c = object_getClass(obj);
        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        for (unsigned int i = 0; i < n && hit.count < 24; i++) {
            NSString *nm = NSStringFromSelector(method_getName(ms[i]));
            if ([nm rangeOfString:@"inger"].location != NSNotFound ||
                [nm rangeOfString:@"Ring"].location != NSNotFound ||
                [nm rangeOfString:@"Muted"].location != NSNotFound ||
                [nm rangeOfString:@"Mute"].location != NSNotFound ||
                [nm rangeOfString:@"ilent"].location != NSNotFound) {
                [hit addObject:nm];
            }
        }
        if (ms) free(ms);
    } @catch (NSException *e) {}
    if (hit.count == 0) return @"-";
    return [hit componentsJoinedByString:@","];
}

static NSString *HMSBProbe(void) {
    NSMutableString *d = [NSMutableString string];
    id rc = HMSBRingerControl(d);
    [d appendFormat:@"rc=%d ", rc ? 1 : 0];
    [d appendFormat:@"has4=%d ", [rc respondsToSelector:@selector(setRingerMuted:withFeedback:reason:clientType:)] ? 1 : 0];
    [d appendFormat:@"has3=%d ", [rc respondsToSelector:@selector(setRingerMuted:withFeedback:reason:)] ? 1 : 0];
    [d appendFormat:@"has2=%d ", [rc respondsToSelector:@selector(setRingerMuted:reason:)] ? 1 : 0];
    [d appendFormat:@"has1=%d ", [rc respondsToSelector:@selector(setRingerMuted:)] ? 1 : 0];
    [d appendFormat:@"isMuted=%d ", HMSBIsMutedOf(rc)];
    [d appendFormat:@"m=[%@] ", HMSBMethodDigest(rc)];
    return d;
}

static NSString *HMSBSet(BOOL want) {
    NSMutableString *d = [NSMutableString string];
    id rc = HMSBRingerControl(d);

    // 备用路 1：SBMediaController（老系统上的总闸）
    if (!rc) {
        id mc = HMSBCall0((id)NSClassFromString(@"SBMediaController"), @"sharedInstance");
        if (mc && ([mc respondsToSelector:@selector(setRingerMuted:)] ||
                   [mc respondsToSelector:@selector(toggleRingerMuted)])) {
            HMNote(d, @"via=SBMediaController ");
            @try {
                if ([mc respondsToSelector:@selector(setRingerMuted:)]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(mc, @selector(setRingerMuted:), want);
                    HMNote(d, @"api=MC.setRingerMuted: ");
                } else {
                    ((void (*)(id, SEL))objc_msgSend)(mc, @selector(toggleRingerMuted));
                    HMNote(d, @"api=MC.toggleRingerMuted ");
                }
            } @catch (NSException *e) {
                return [NSString stringWithFormat:@"EXC-mc %@ %@", e.reason, d];
            }
            usleep(200000);
            int now = HMSBIsMutedOf(mc);
            [d appendFormat:@"now=%d ", now];
            return [NSString stringWithFormat:@"ok=%d %@", (now == (want ? 1 : 0)) ? 1 : 0, d];
        }
        HMNote(d, @"no-any-source ");
        return [NSString stringWithFormat:@"FAIL-no-ringerControl %@", d];
    }

    [d appendFormat:@"before=%d ", HMSBIsMutedOf(rc)];

    @try {
        if ([rc respondsToSelector:@selector(setRingerMuted:withFeedback:reason:clientType:)]) {
            ((void (*)(id, SEL, BOOL, BOOL, id, unsigned int))objc_msgSend)(rc,
                @selector(setRingerMuted:withFeedback:reason:clientType:), want, YES, @"HapticSwitcher", 2u);
            HMNote(d, @"api=4arg ");
        } else if ([rc respondsToSelector:@selector(setRingerMuted:withFeedback:reason:)]) {
            ((void (*)(id, SEL, BOOL, BOOL, id))objc_msgSend)(rc,
                @selector(setRingerMuted:withFeedback:reason:), want, YES, @"HapticSwitcher");
            HMNote(d, @"api=3arg ");
        } else if ([rc respondsToSelector:@selector(setRingerMuted:reason:)]) {
            ((void (*)(id, SEL, BOOL, id))objc_msgSend)(rc,
                @selector(setRingerMuted:reason:), want, @"HapticSwitcher");
            HMNote(d, @"api=2arg ");
        } else if ([rc respondsToSelector:@selector(setRingerMuted:)]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(rc, @selector(setRingerMuted:), want);
            HMNote(d, @"api=1arg ");
        } else {
            // 最后一手：KVC 直接写属性（SBSoundDefaults 上 ringerMuted 是 readwrite）
            BOOL wrote = NO;
            @try {
                [rc setValue:@(want) forKey:@"ringerMuted"];
                wrote = YES;
                HMNote(d, @"api=KVC.ringerMuted ");
            } @catch (NSException *e1) {
                @try {
                    [rc setValue:@(want) forKey:@"silentModeEnabled"];
                    wrote = YES;
                    HMNote(d, @"api=KVC.silentModeEnabled ");
                } @catch (NSException *e2) {}
            }
            if (!wrote) {
                [d appendFormat:@"m=[%@] ", HMSBMethodDigest(rc)];
                return [NSString stringWithFormat:@"FAIL-no-setter %@", d];
            }
        }
    } @catch (NSException *e) {
        return [NSString stringWithFormat:@"EXC-set %@ %@", e.reason, d];
    }

    usleep(200000);
    int now = HMSBIsMutedOf(rc);
    [d appendFormat:@"now=%d ", now];
    if (now != (want ? 1 : 0)) [d appendFormat:@"m=[%@] ", HMSBMethodDigest(rc)];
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
    HMSBWrite(@"loaded v3 (ready)");
    @try {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                                        HMSBNotifyCallback, kNotifyName, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    } @catch (NSException *e) {}
}