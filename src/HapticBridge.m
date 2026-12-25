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
