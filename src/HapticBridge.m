#import <stdio.h>
#import "HapticBridge.h"
#import "HapticPrefs.h"
#import "SilentMode.h"

int HapticBridgeApply(int target, int state) {
    if (target < 0 || target >= HapticToggleCount) return 0;
    HapticPrefs *prefs = [HapticPrefs shared];
    HapticToggle t = (HapticToggle)target;

    BOOL want;
    if (state == 2) {
        want = ![prefs readBoolForToggle:t];
    } else {
        want = (state == 1);
    }
    NSString *err = nil;
    BOOL ok = [prefs writeBool:want forToggle:t error:&err];
    [prefs appendLog:[NSString stringWithFormat:@"快捷指令(原生) %@ → %@ 结果=%@",
                      @[@"响铃", @"静音", @"系统"][t], want ? @"开" : @"关", ok ? @"OK" : @"FAIL"]];
    return ok ? 1 : 0;
}

int HapticBridgeApplyEx(int target, int state, char *code, int codeLen) {
    if (target < 0 || target >= HapticToggleCount) {
        if (code && codeLen > 0) snprintf(code, codeLen, "FAIL-target");
        return 0;
    }
    @autoreleasepool {
        HapticPrefs *prefs = [HapticPrefs shared];
        HapticToggle t = (HapticToggle)target;
        BOOL want;
        if (state == 2) {
            want = ![prefs readBoolForToggle:t];
        } else {
            want = (state == 1);
        }
        [prefs appendLog:[NSString stringWithFormat:@"intent 进入 %@ → %@",
                          @[@"响铃", @"静音", @"系统"][t], want ? @"开" : @"关"]];
        NSString *res = [prefs writeBoolDetailed:want forToggle:t];
        [prefs appendLog:[NSString stringWithFormat:@"intent 结果 %@ = %@",
                          @[@"响铃", @"静音", @"系统"][t], res]];
        if (code && codeLen > 0) snprintf(code, codeLen, "%s", res.UTF8String ?: "FAIL-unknown");
        return [res hasPrefix:@"OK"] ? 1 : 0;
    }
}

void HapticBridgeLog(const char *msg) {
    if (!msg) return;
    @autoreleasepool {
        NSString *s = [NSString stringWithUTF8String:msg];
        if (!s) s = [NSString stringWithFormat:@"%s", msg];
        [[HapticPrefs shared] appendLog:s];
    }
}

int HapticBridgeState(char *buf, int buflen) {
    @autoreleasepool {
        NSString *r = [[HapticPrefs shared] stateReport];
        if (buf && buflen > 0) snprintf(buf, buflen, "%s", r.UTF8String ?: "-");
        return 1;
    }
}

#pragma mark - 静音 / 响铃（AVSystemController）

int HapticBridgeSilentGet(void) {
    @autoreleasepool {
        NSString *d = nil;
        int v = HMSilentGet(&d);
        HapticPrefs *p = [HapticPrefs shared];
        [p appendLog:[NSString stringWithFormat:@"silent get=%d (%@)", v, d ?: @"-"]];
        if (v < 0) {
            [p appendLog:[NSString stringWithFormat:@"silent diag %@", HMSilentDiagnostics()]];
        }
        return v;
    }
}

int HapticBridgeSilentSet(int silent, char *code, int codeLen) {
    @autoreleasepool {
        HapticPrefs *p = [HapticPrefs shared];
        [p appendLog:[NSString stringWithFormat:@"intent silent → %@", silent ? @"静音" : @"响铃"]];

        NSString *d = nil;
        int r = HMSilentSet(silent ? 1 : 0, &d);
        int now = HMSilentGet(NULL);

        NSString *codeStr = @"OK-silent";
        if (r == -1) codeStr = @"FAIL-noclass";
        else if (r == -3) codeStr = @"FAIL-noset";
        else if (r == -4) codeStr = @"FAIL-reject";
        else if (r == -5) codeStr = @"FAIL-readback";
        else if (r != 0) codeStr = @"FAIL-unknown";

        [p appendLog:[NSString stringWithFormat:@"intent silent 结果 %@ (ret=%d read=%d %@)",
                      codeStr, r, now, d ?: @"-"]];
        if (r != 0) {
            [p appendLog:[NSString stringWithFormat:@"silent diag %@", HMSilentDiagnostics()]];
        }
        if (code && codeLen > 0) snprintf(code, codeLen, "%s", codeStr.UTF8String ?: "FAIL-unknown");
        return (r == 0) ? 1 : 0;
    }
}

int HapticBridgeSilentReport(char *buf, int buflen) {
    @autoreleasepool {
        NSString *s = HMSilentDiagnostics();
        if (buf && buflen > 0) snprintf(buf, buflen, "%s", s.UTF8String ?: "-");
        return 1;
    }
}

#pragma mark - 睡眠联动（关振动 / 恢复原值）

static NSString *const kSleepSnapDone   = @"SleepSnapDone";
static NSString *const kSleepSnapRing   = @"SleepSnapRing";
static NSString *const kSleepSnapSilent = @"SleepSnapSilent";

int HapticBridgeSleepMuteVibration(char *code, int codeLen) {
    @autoreleasepool {
        HapticPrefs *p = [HapticPrefs shared];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];

        // 只在第一次记原值，睡眠期间反复触发不会把"关"当成原值存进去
        if (![ud boolForKey:kSleepSnapDone]) {
            BOOL ring = [p readBoolForToggle:HapticToggleRing];
            BOOL sil  = [p readBoolForToggle:HapticToggleSilent];
            [ud setBool:ring forKey:kSleepSnapRing];
            [ud setBool:sil  forKey:kSleepSnapSilent];
            [ud setBool:YES  forKey:kSleepSnapDone];
            [ud synchronize];
            [p appendLog:[NSString stringWithFormat:@"sleep 记录原值 ring=%d silent=%d", ring ? 1 : 0, sil ? 1 : 0]];
        }

        NSString *r1 = [p writeBoolDetailed:NO forToggle:HapticToggleRing];
        NSString *r2 = [p writeBoolDetailed:NO forToggle:HapticToggleSilent];
        BOOL ok1 = [r1 hasPrefix:@"OK"], ok2 = [r2 hasPrefix:@"OK"];
        [p appendLog:[NSString stringWithFormat:@"sleep 关振动 ring=%@ silent=%@", r1, r2]];

        const char *c = ok1 ? (ok2 ? "OK-sleep" : "FAIL-silent") : "FAIL-ring";
        if (code && codeLen > 0) snprintf(code, codeLen, "%s", c);
        return (ok1 && ok2) ? 1 : 0;
    }
}

int HapticBridgeSleepRestoreVibration(char *code, int codeLen) {
    @autoreleasepool {
        HapticPrefs *p = [HapticPrefs shared];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];

        BOOL done = [ud boolForKey:kSleepSnapDone];
        BOOL ring = done ? [ud boolForKey:kSleepSnapRing] : YES;
        BOOL sil  = done ? [ud boolForKey:kSleepSnapSilent] : YES;

        NSString *r1 = [p writeBoolDetailed:ring forToggle:HapticToggleRing];
        NSString *r2 = [p writeBoolDetailed:sil  forToggle:HapticToggleSilent];
        BOOL ok1 = [r1 hasPrefix:@"OK"], ok2 = [r2 hasPrefix:@"OK"];
        [p appendLog:[NSString stringWithFormat:@"sleep 恢复 ring=%d(%@) silent=%d(%@) 有记录=%d",
                      ring ? 1 : 0, r1, sil ? 1 : 0, r2, done ? 1 : 0]];

        if (ok1 && ok2 && done) {
            [ud setBool:NO forKey:kSleepSnapDone];
            [ud synchronize];
        }

        const char *c = !ok1 ? "FAIL-ring" : (!ok2 ? "FAIL-silent" : (done ? "OK-restore" : "OK-restore-default"));
        if (code && codeLen > 0) snprintf(code, codeLen, "%s", c);
        return (ok1 && ok2) ? 1 : 0;
    }
}
