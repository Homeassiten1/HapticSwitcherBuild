//
//  SilentMode.m  (v4.8)
//  真·静音 / 响铃。
//
//  证据链（全部来自真机日志 + GitHub 头文件/反编译）：
//   · 16.2 的 AVSystemController 方法表 n=50，全量打印确认：
//     getSilentMode / getSilentMode:error: / setSilentMode: / setSilentMode:error: /
//     setSilentMode:untilTime:reason:clientType:  **全部为 0**（一个都没有）。
//   · iOS 17 头文件里 AVSystemController 才有这几个静音方法（共 69 个方法），
//     SpringBoard 的 SBRingerControl 也是调 setSilentMode:untilTime:reason:clientType:。
//   · 真身其实在 mediaserverd 的 MXSessionManager（MediaExperience.framework）：
//       + (id)sharedInstance;
//       - (bool)silentModeEnabled;
//       - (void)updateSilentModeState:(bool) untilTime:(id) withReason:(id) forClientType:(unsigned)
//                              updateForStartup:(bool);
//     并把它发布成 notify 状态：com.apple.mediaexperience.silentmode（+ springboard.ringerstate）。
//
//  v4.7 只做真静音，**彻底删掉铃声音量那套**（用户明确否决：最低音量只有一格，不是静音）。
//  写入按四条路依次试，每条都用「音频探针」客观验证是否真的静音了：
//    ④ SpringBoard 插件（HapticSilent.dylib，唯一确定可行的真静音入口）
//    ① AVSystemController 的 4/3/2/1 参 setSilentMode（16.2 没有，17+ 有）
//    ①b AVSystemController 的属性通道 setAttribute:forKey:error:
//        —— 16.2 上这个方法真实存在，SBRingerControl 16.x 的最后一跳很可能就是它。
//           ring 相关 key 名未标定，v4.7 依次试 RingerMuted / SilentMode / RingerMode /
//           Mute / SilentModeEnabled / RingMute，每个都"写入→回读→音频探针"三重判定。
//    ② MediaExperience 的 MXSessionManager（updateSilentModeState / setSilentModeEnabled）
//    ③ notify 状态 com.apple.mediaexperience.silentmode（两种取值都试）
//  读状态：真 getter → MXSessionManager.silentModeEnabled → ToneLibrary → 音频探针
//

#import "SilentMode.h"
#import "HapticPrefs.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <notify.h>
#import <AudioToolbox/AudioToolbox.h>
#import <string.h>

static NSString *const kClsName = @"AVSystemController";
static const char *const kNotifySilent = "com.apple.mediaexperience.silentmode";
static const char *const kNotifyRingerState = "com.apple.springboard.ringerstate";
// SpringBoard 插件（HapticSilent.dylib）的请求/状态文件与 Darwin 通知
static NSString *const kSBReqPath  = @"/var/mobile/Library/Preferences/com.developlab.hapticswitcher.silentreq";
static NSString *const kSBStatPath = @"/var/mobile/Library/Preferences/com.developlab.hapticswitcher.silentstatus";
static const char *const kSBNotify  = "com.developlab.hapticsw.silent";

#pragma mark - 通用

static void HMLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [[HapticPrefs shared] appendLog:s];
}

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

#pragma mark - AVSystemController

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

static id HMSysCtl(void) {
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
    } @catch (NSException *e) { inst = nil; }
    return inst;
}

#pragma mark - MXSessionManager（mediaserverd 的真身）

static Class HMMXClass(void) {
    static Class c = Nil;
    static BOOL tried = NO;
    if (!tried) {
        tried = YES;
        dlopen("/System/Library/PrivateFrameworks/MediaExperience.framework/MediaExperience", RTLD_LAZY);
        c = NSClassFromString(@"MXSessionManager");
    }
    return c;
}

static id HMMXShared(void) {
    static id inst = nil;
    static BOOL tried = NO;
    if (tried) return inst;
    tried = YES;
    Class c = HMMXClass();
    if (!c) return nil;
    if (!class_getClassMethod(c, @selector(sharedInstance))) return nil;
    @try {
        inst = ((id (*)(id, SEL))objc_msgSend)((id)c, @selector(sharedInstance));
    } @catch (NSException *e) { inst = nil; }
    return inst;
}

static NSArray *HMMXCandidates(void) {
    return @[@"updateSilentModeState:untilTime:withReason:forClientType:updateForStartup:",
             @"setSilentModeEnabled:", @"setSilentModeEnabledUntilTime:",
             @"silentModeEnabled", @"ringerIsOnChanged:"];
}

#pragma mark - ToneLibrary 读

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

#pragma mark - 音频探针（客观判据）

static int HMProbeDone = 0;
static double HMProbeStart = 0;
static double HMProbeDur = 0;

static void HMProbeCompletion(SystemSoundID ssid, void *clientData) {
    HMProbeDur = CFAbsoluteTimeGetCurrent() - HMProbeStart;
    HMProbeDone = 1;
}

/// 生成一个 seconds 秒的静音 wav（8k / 16bit / mono）
static BOOL HMEnsureSilentWav(NSString *path, double seconds) {
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) return YES;

    uint32_t sampleRate = 8000;
    uint32_t samples = (uint32_t)(sampleRate * seconds);
    uint32_t dataBytes = samples * 2;

    NSMutableData *d = [NSMutableData data];
    const char *riff = "RIFF";
    [d appendBytes:riff length:4];
    uint32_t chunkSize = 36 + dataBytes;
    [d appendBytes:&chunkSize length:4];
    const char *wave = "WAVEfmt ";
    [d appendBytes:wave length:8];
    uint32_t sub1 = 16;
    [d appendBytes:&sub1 length:4];
    uint16_t fmt = 1, channels = 1, blockAlign = 2, bits = 16;
    [d appendBytes:&fmt length:2];
    [d appendBytes:&channels length:2];
    [d appendBytes:&sampleRate length:4];
    uint32_t byteRate = sampleRate * 2;
    [d appendBytes:&byteRate length:4];
    [d appendBytes:&blockAlign length:2];
    [d appendBytes:&bits length:2];
    const char *dataTag = "data";
    [d appendBytes:dataTag length:4];
    [d appendBytes:&dataBytes length:4];
    [d appendData:[NSMutableData dataWithLength:dataBytes]];

    return [d writeToFile:path atomically:YES];
}

int HMSilentAudioProbe(void) {
    @autoreleasepool {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"hs_probe_silent.wav"];
        if (!HMEnsureSilentWav(path, 0.30)) return -1;

        NSURL *u = [NSURL fileURLWithPath:path];
        SystemSoundID sid = 0;
        if (AudioServicesCreateSystemSoundID((__bridge CFURLRef)u, &sid) != kAudioServicesNoError) return -1;

        HMProbeDone = 0;
        HMProbeDur = 0;
        AudioServicesAddSystemSoundCompletion(sid, NULL, NULL, HMProbeCompletion, NULL);
        HMProbeStart = CFAbsoluteTimeGetCurrent();
        AudioServicesPlaySystemSound(sid);

        double deadline = CFAbsoluteTimeGetCurrent() + 1.5;
        while (!HMProbeDone && CFAbsoluteTimeGetCurrent() < deadline) usleep(20000);

        AudioServicesRemoveSystemSoundCompletion(sid);
        AudioServicesDisposeSystemSoundID(sid);

        if (!HMProbeDone) return -1;
        return (HMProbeDur < 0.10) ? 1 : 0;
    }
}

#pragma mark - 读

int HMSilentGet(NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";

        // 1) AVSystemController 的真 getter（17+ 才有）
        id svc = HMSysCtl();
        if (svc) {
            if (HMHas(svc, @selector(getSilentMode), 0)) {
                BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(svc, @selector(getSilentMode));
                if (detail) *detail = @"getSilentMode";
                return b ? 1 : 0;
            }
            if (HMSelExists(svc, @"getSilentMode:error:", 2)) {
                BOOL v = 0;
                int slot[8] = {0};
                void *ep = slot;
                if (((BOOL (*)(id, SEL, BOOL *, void *))objc_msgSend)(svc,
                        NSSelectorFromString(@"getSilentMode:error:"), &v, ep)) {
                    if (detail) *detail = @"getSilentMode:error:";
                    return v ? 1 : 0;
                }
            }
        }

        // 2) MXSessionManager.silentModeEnabled
        id mx = HMMXShared();
        if (mx && HMHas(mx, @selector(silentModeEnabled), 0)) {
            BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(mx, @selector(silentModeEnabled));
            if (detail) *detail = [NSString stringWithFormat:@"MX(%d)", b ? 1 : 0];
            return b ? 1 : 0;
        }

        // 3) ToneLibrary
        long long raw = -999;
        int tone = HMToneSilentGet(&raw);
        if (tone >= 0) {
            if (detail) *detail = [NSString stringWithFormat:@"Tone(%lld)", raw];
            return tone;
        }

        // 4) 音频探针
        int ap = HMSilentAudioProbe();
        if (ap >= 0) {
            if (detail) *detail = [NSString stringWithFormat:@"audio(%d)", ap];
            return ap;
        }

        if (detail) *detail = @"FAIL-读不到";
        return -1;
    }
}

#pragma mark - 写

/// ① AVSystemController
static int HMSysCtlSet(int silent, NSString **used) {
    id svc = HMSysCtl();
    if (!svc) return -1;

    SEL s4 = NSSelectorFromString(@"setSilentMode:untilTime:reason:clientType:");
    if (HMHas(svc, s4, 4)) {
        BOOL ok = ((BOOL (*)(id, SEL, BOOL, id, id, unsigned int))objc_msgSend)(svc, s4,
                    silent ? YES : NO, nil, @"HapticSwitcher", 1u);
        if (used) *used = @"AVSC 4参";
        return ok ? 0 : -4;
    }
    SEL s3 = NSSelectorFromString(@"setSilentMode:untilTime:");
    if (HMHas(svc, s3, 2)) {
        BOOL ok = ((BOOL (*)(id, SEL, BOOL, id))objc_msgSend)(svc, s3, silent ? YES : NO, nil);
        if (used) *used = @"AVSC 3参";
        return ok ? 0 : -4;
    }
    if (HMHas(svc, @selector(setSilentMode:error:), 2)) {
        int slot[8] = {0};
        void *ep = slot;
        BOOL ok = ((BOOL (*)(id, SEL, BOOL, void *))objc_msgSend)(svc,
                    @selector(setSilentMode:error:), silent ? YES : NO, ep);
        if (used) *used = @"AVSC 2参";
        return ok ? 0 : -4;
    }
    if (HMHas(svc, @selector(setSilentMode:), 1)) {
        BOOL ok = ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(svc, @selector(setSilentMode:), silent ? YES : NO);
        if (used) *used = @"AVSC 1参";
        return ok ? 0 : -4;
    }
    return -1;
}

/// ①b AVSystemController 的属性通道 setAttribute:forKey:error:
/// 16.2 上这是唯一真实存在的"写"方法（真机方法表里有），ring 相关 key 未标定 → 逐个试。
/// 返回 0 = 调用返回 YES（是否真静音交给音频探针判定）；-1 无此方法；-4 调用失败/抛异常
static int HMSysCtlAttrSet(NSString *key, int silent, NSString **info) {
    id svc = HMSysCtl();
    if (!svc) { if (info) *info = [NSString stringWithFormat:@"%@ 无svc", key]; return -1; }
    SEL s = NSSelectorFromString(@"setAttribute:forKey:error:");
    if (!HMHas(svc, s, 3)) { if (info) *info = [NSString stringWithFormat:@"%@ 无setAttribute", key]; return -1; }

    int slot[8] = {0};
    void *ep = slot;
    BOOL ok = NO;
    @try {
        ok = ((BOOL (*)(id, SEL, id, id, void *))objc_msgSend)(svc, s, @(silent ? YES : NO), key, ep);
    } @catch (NSException *e) {
        if (info) *info = [NSString stringWithFormat:@"%@ 异常", key];
        return -4;
    }

    NSString *rb = @"-";
    if (HMHas(svc, @selector(attributeForKey:), 1)) {
        id v = nil;
        @try { v = ((id (*)(id, SEL, id))objc_msgSend)(svc, @selector(attributeForKey:), key); }
        @catch (NSException *e) { v = nil; }
        rb = v ? [NSString stringWithFormat:@"%@", v] : @"nil";
    }
    if (info) *info = [NSString stringWithFormat:@"%@ ok=%d rb=%@", key, ok ? 1 : 0, rb];
    return ok ? 0 : -4;
}

/// ② MXSessionManager
static int HMMXSet(int silent, NSString **used) {
    id mx = HMMXShared();
    if (!mx) return -1;

    SEL s5 = @selector(updateSilentModeState:untilTime:withReason:forClientType:updateForStartup:);
    if (HMHas(mx, s5, 5)) {
        ((void (*)(id, SEL, BOOL, id, id, unsigned int, BOOL))objc_msgSend)(mx, s5,
            silent ? YES : NO, nil, @"HapticSwitcher", 1u, NO);
        if (used) *used = @"MX updateSilentModeState";
        return 0;
    }
    if (HMHas(mx, @selector(setSilentModeEnabled:), 1)) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(mx, @selector(setSilentModeEnabled:), silent ? YES : NO);
        if (used) *used = @"MX setSilentModeEnabled";
        return 0;
    }
    return -1;
}

/// ③ notify 状态
static int HMNotifySetValue(uint64_t v, uint64_t *readback) {
    int token = 0;
    if (notify_register_check(kNotifySilent, &token) != NOTIFY_STATUS_OK) return -1;
    uint32_t rc = notify_set_state(token, v);
    notify_post(kNotifySilent);
    notify_post(kNotifyRingerState);
    uint64_t nv = 0;
    notify_get_state(token, &nv);
    if (readback) *readback = nv;
    notify_cancel(token);
    return (rc == NOTIFY_STATUS_OK) ? 0 : -2;
}

#pragma mark - ④ SpringBoard 插件（HapticSilent.dylib，TrollFools 注入）

/// 插件是否注入过：状态文件里会有 "loaded"
static BOOL HMSBInstalled(NSString **stateLine) {
    NSString *st = [NSString stringWithContentsOfFile:kSBStatPath encoding:NSUTF8StringEncoding error:NULL];
    if (st && stateLine) *stateLine = st;
    return (st.length > 0 && [st rangeOfString:@"loaded"].location != NSNotFound);
}

/// 返回 0 成功 / -1 没装插件 / -2 超时没回应 / -5 插件报失败
static int HMSBSet(int silent, NSString **detail) {
    NSString *token = [NSString stringWithFormat:@"%.0f", CFAbsoluteTimeGetCurrent() * 1000.0];
    NSString *req = [NSString stringWithFormat:@"%d|%@", silent ? 1 : 0, token];
    NSError *err = nil;
    if (![req writeToFile:kSBReqPath atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
        if (detail) *detail = [NSString stringWithFormat:@"请求文件写不进(%@)", err.localizedDescription ?: @"?"];
        return -1;
    }
    notify_post(kSBNotify);

    for (int i = 0; i < 25; i++) {
        usleep(100000);
        NSString *st = [NSString stringWithContentsOfFile:kSBStatPath encoding:NSUTF8StringEncoding error:NULL];
        if (!st) continue;
        if ([st rangeOfString:token].location != NSNotFound) {
            if (detail) *detail = st;
            return ([st rangeOfString:@"ok=1"].location != NSNotFound) ? 0 : -5;
        }
    }
    if (detail) *detail = @"插件没回应（Darwin 通知没到或 SpringBoard 未注入）";
    return -2;
}

int HMSilentSet(int silent, NSString **detail) {
    @autoreleasepool {
        if (detail) *detail = @"";
        int want = silent ? 1 : 0;

        // 开局先测真实状态：探针本身会抖，必须连续两次一致才算"已是目标状态"，
        // 否则会出现"什么都没做却报成功"的假结果（v4.7 真机日志里见过）
        int apBefore = HMSilentAudioProbe();
        int apAgain = HMSilentAudioProbe();
        HMLog(@"静音 起始 音频探针=%d/%d", apBefore, apAgain);
        if (apBefore == want && apAgain == want) {
            if (detail) *detail = @"已是目标状态";
            return 0;
        }

        // ④① 优先：SpringBoard 插件（16.2 上唯一真静音入口）
        NSString *sbState = nil;
        if (HMSBInstalled(&sbState)) {
            NSString *sbDetail = nil;
            int r0 = HMSBSet(want, &sbDetail);
            HMLog(@"静音 ④SB插件 返回=%d (%@)", r0, sbDetail ?: @"-");
            if (r0 == 0) {
                usleep(200000);
                int ap = HMSilentAudioProbe();
                HMLog(@"静音 ④SB插件 后 音频探针=%d", ap);
                if (ap == want || ap < 0) {   // 探针失败时以插件自报 ok=1 为准
                    if (detail) *detail = [NSString stringWithFormat:@"SB插件 %@", sbDetail ?: @""];
                    return 0;
                }
            }
        } else {
            HMLog(@"静音 ④SB插件 未注入");
        }

        // ① AVSystemController
        NSString *used = nil;
        int r1 = HMSysCtlSet(want, &used);
        HMLog(@"静音 ①AVSC %@ 返回=%d", used ?: @"(无此方法)", r1);
        if (r1 == 0) {
            usleep(250000);
            int ap = HMSilentAudioProbe();
            HMLog(@"静音 ①AVSC 后 音频探针=%d", ap);
            if (ap == want) {
                if (detail) *detail = [NSString stringWithFormat:@"%@ 生效", used];
                return 0;
            }
        }

        // ①b AVSystemController 的属性通道（16.2 上真实存在的写口，ring key 逐个标定）
        NSArray *attrKeys = @[@"RingerMuted", @"SilentMode", @"RingerMode",
                              @"Mute", @"SilentModeEnabled", @"RingMute"];
        for (NSString *key in attrKeys) {
            NSString *ainfo = nil;
            int r1b = HMSysCtlAttrSet(key, want, &ainfo);
            HMLog(@"静音 ①b属性 %@ 返回=%d", ainfo ?: @"-", r1b);
            if (r1b != 0) continue;
            usleep(200000);
            int ap = HMSilentAudioProbe();
            HMLog(@"静音 ①b属性(%@) 后 音频探针=%d", key, ap);
            if (ap == want) {
                if (detail) *detail = [NSString stringWithFormat:@"属性通道 %@ 生效", key];
                return 0;
            }
        }

        // ② MXSessionManager
        used = nil;
        int r2 = HMMXSet(want, &used);
        HMLog(@"静音 ②MX %@ 返回=%d", used ?: @"(无此方法)", r2);
        if (r2 == 0) {
            usleep(300000);
            int ap = HMSilentAudioProbe();
            HMLog(@"静音 ②MX 后 音频探针=%d", ap);
            if (ap == want) {
                if (detail) *detail = [NSString stringWithFormat:@"%@ 生效", used];
                return 0;
            }
        }

        // ③ notify（两种取值都试，谁把探针变成目标状态就用谁）
        for (int v = 0; v <= 1; v++) {
            uint64_t rb = 999;
            int r3 = HMNotifySetValue((uint64_t)v, &rb);
            HMLog(@"静音 ③notify set=%d 返回=%d 回读=%llu", v, r3, rb);
            if (r3 != 0) break;
            usleep(250000);
            int ap = HMSilentAudioProbe();
            HMLog(@"静音 ③notify(%d) 后 音频探针=%d", v, ap);
            if (ap == want) {
                if (detail) *detail = [NSString stringWithFormat:@"notify=%d 生效", v];
                return 0;
            }
        }

        if (detail) *detail = @"三条路都没生效（16.2 无软件静音入口）";
        return -3;
    }
}

#pragma mark - 探针

NSString *HMSilentProbe(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        id svc = HMSysCtl();

        NSArray *cands = @[@"getSilentMode", @"getSilentMode:error:", @"setSilentMode:",
                           @"setSilentMode:error:", @"setSilentMode:untilTime:reason:clientType:"];
        [s appendString:@"AVSC["];
        for (NSString *nm in cands) {
            BOOL has = svc ? (class_getInstanceMethod(object_getClass(svc), NSSelectorFromString(nm)) != NULL) : NO;
            [s appendFormat:@"%@=%d ", nm, has ? 1 : 0];
        }
        [s appendString:@"] "];
        [s appendFormat:@"attrSet=%d attrGet=%d ",
            (svc && HMHas(svc, NSSelectorFromString(@"setAttribute:forKey:error:"), 3)) ? 1 : 0,
            (svc && HMHas(svc, @selector(attributeForKey:), 1)) ? 1 : 0];

        Class mx = HMMXClass();
        [s appendFormat:@"MXcls=%d ", mx ? 1 : 0];
        id mxi = HMMXShared();
        if (mxi) {
            [s appendString:@"MX["];
            for (NSString *nm in HMMXCandidates()) {
                BOOL has = (class_getInstanceMethod(object_getClass(mxi), NSSelectorFromString(nm)) != NULL);
                [s appendFormat:@"%@=%d ", nm, has ? 1 : 0];
            }
            [s appendString:@"] "];
            if (HMHas(mxi, @selector(silentModeEnabled), 0)) {
                BOOL b = ((BOOL (*)(id, SEL))objc_msgSend)(mxi, @selector(silentModeEnabled));
                [s appendFormat:@"mxEnabled=%d ", b ? 1 : 0];
            }
        }

        int token = 0;
        if (notify_register_check(kNotifySilent, &token) == NOTIFY_STATUS_OK) {
            uint64_t nv = 999;
            notify_get_state(token, &nv);
            notify_cancel(token);
            [s appendFormat:@"notifyState=%llu ", nv];
        } else {
            [s appendString:@"notifyState=ERR "];
        }

        long long raw = -999;
        int tone = HMToneSilentGet(&raw);
        [s appendFormat:@"tone=%d(raw=%lld) ", tone, raw];

        NSString *sbState = nil;
        BOOL sbIn = HMSBInstalled(&sbState);
        [s appendFormat:@"sb=%d ", sbIn ? 1 : 0];
        if (sbState.length > 0 && sbState.length < 160) {
            [s appendFormat:@"sbState(%@) ", [sbState stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
        }

        [s appendFormat:@"audio=%d", HMSilentAudioProbe()];
        return s;
    }
}

#pragma mark - 体检（不写任何东西）

NSString *HMSilentQuickReport(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        Class c = NSClassFromString(kClsName);
        [s appendFormat:@"cls=%@ fw=%@ ", c ? @"1" : @"0", HMLoadClass() ?: @"nil"];
        if (c) {
            unsigned int n = 0;
            Method *ms = class_copyMethodList(c, &n);
            [s appendFormat:@"n=%u ", n];
            if (ms) free(ms);
        }
        [s appendFormat:@"MXcls=%d ", HMMXClass() ? 1 : 0];
        return s;
    }
}

#pragma mark - 诊断

NSString *HMSilentDiagnostics(void) {
    @autoreleasepool {
        NSMutableString *s = [NSMutableString string];
        [s appendFormat:@"uid=%d ", (int)getuid()];
        [s appendFormat:@"|%@ ", HMSilentProbe()];
        NSString *d = nil;
        int v = HMSilentGet(&d);
        [s appendFormat:@"|get=%d(%@)", v, d ?: @"-"];
        return s;
    }
}