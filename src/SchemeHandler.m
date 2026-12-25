#import "SchemeHandler.h"
#import "HapticPrefs.h"

typedef NS_ENUM(NSInteger, SchemeAction) {
    SchemeActionNone = 0,
    SchemeActionOn,
    SchemeActionOff,
    SchemeActionToggle,
};

@implementation SchemeHandler

+ (SchemeAction)actionFromString:(NSString *)s {
    NSString *v = [[s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if (v.length == 0) return SchemeActionNone;
    if ([v isEqualToString:@"1"] || [v isEqualToString:@"on"] || [v isEqualToString:@"true"] ||
        [v isEqualToString:@"开"] || [v isEqualToString:@"yes"] || [v isEqualToString:@"enable"]) return SchemeActionOn;
    if ([v isEqualToString:@"0"] || [v isEqualToString:@"off"] || [v isEqualToString:@"false"] ||
        [v isEqualToString:@"关"] || [v isEqualToString:@"no"] || [v isEqualToString:@"disable"]) return SchemeActionOff;
    if ([v isEqualToString:@"toggle"] || [v isEqualToString:@"flip"] || [v isEqualToString:@"切换"]) return SchemeActionToggle;
    return SchemeActionNone;
}

+ (nullable NSNumber *)toggleFromName:(NSString *)name {
    NSString *n = [name lowercaseString];
    if ([n isEqualToString:@"ring"] || [n isEqualToString:@"r"] || [n isEqualToString:@"响铃"]) return @(HapticToggleRing);
    if ([n isEqualToString:@"silent"] || [n isEqualToString:@"s"] || [n isEqualToString:@"静音"]) return @(HapticToggleSilent);
    if ([n isEqualToString:@"system"] || [n isEqualToString:@"y"] || [n isEqualToString:@"系统"]) return @(HapticToggleSystem);
    return nil;
}

+ (NSString *)nameOfToggle:(HapticToggle)t {
    return @[@"ring", @"silent", @"system"][t];
}

+ (BOOL)applyAction:(SchemeAction)action toToggle:(HapticToggle)t {
    if (action == SchemeActionNone) return NO;
    HapticPrefs *prefs = [HapticPrefs shared];
    BOOL want;
    if (action == SchemeActionToggle) {
        want = ![prefs readBoolForToggle:t];
    } else {
        want = (action == SchemeActionOn);
    }
    NSString *err = nil;
    BOOL ok = [prefs writeBool:want forToggle:t error:&err];
    [prefs appendLog:[NSString stringWithFormat:@"快捷指令 %@ → %@ 结果=%@",
                      [self nameOfToggle:t], want ? @"开" : @"关", ok ? @"OK" : @"FAIL"]];
    return ok;
}

+ (BOOL)handleURL:(NSURL *)url {
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString;
    if (![scheme isEqualToString:@"hapticsw"] && ![scheme isEqualToString:@"tactilesw"]) return NO;

    // 取出 query
    NSMutableDictionary<NSString *, NSString *> *q = [NSMutableDictionary dictionary];
    for (NSString *pair in [url.query componentsSeparatedByString:@"&"]) {
        NSArray *kv = [pair componentsSeparatedByString:@"="];
        if (kv.count == 2) {
            q[[kv[0] lowercaseString]] = [kv[1] stringByRemovingPercentEncoding] ?: kv[1];
        }
    }

    // host 是动作，path 是参数：hapticsw://ring/on
    NSString *action = [url.host lowercaseString] ?: @"";
    NSString *arg = [[url.path stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]] lowercaseString];

    BOOL any = NO;

    if ([action isEqualToString:@"all"] || [action isEqualToString:@"allon"] || [action isEqualToString:@"alloff"]) {
        SchemeAction a = SchemeActionToggle;
        if ([action isEqualToString:@"allon"]) a = SchemeActionOn;
        else if ([action isEqualToString:@"alloff"]) a = SchemeActionOff;
        else {
            a = [self actionFromString:arg];
            if (a == SchemeActionNone) a = [self actionFromString:q[@"v"]];
            if (a == SchemeActionNone) a = SchemeActionToggle;
        }
        for (NSInteger i = 0; i < HapticToggleCount; i++) {
            if ([self applyAction:a toToggle:(HapticToggle)i]) any = YES;
        }
        return any;
    }

    if ([action isEqualToString:@"set"] || [action isEqualToString:@"apply"] || action.length == 0) {
        for (NSString *k in q) {
            NSNumber *idx = [self toggleFromName:k];
            if (!idx) continue;
            if ([self applyAction:[self actionFromString:q[k]] toToggle:(HapticToggle)idx.integerValue]) any = YES;
        }
        return any;
    }

    NSNumber *idx = [self toggleFromName:action];
    if (idx) {
        SchemeAction a = [self actionFromString:arg];
        if (a == SchemeActionNone) a = [self actionFromString:q[@"v"]];
        if (a == SchemeActionNone) a = SchemeActionToggle;
        return [self applyAction:a toToggle:(HapticToggle)idx.integerValue];
    }

    return NO;
}

@end