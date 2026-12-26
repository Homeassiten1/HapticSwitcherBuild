#import <stdio.h>
#import "HapticBridge.h"
#import "HapticPrefs.h"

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
