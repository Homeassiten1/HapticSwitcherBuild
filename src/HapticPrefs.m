#import "HapticPrefs.h"
#import <unistd.h>
#import <spawn.h>
#import <UIKit/UIKit.h>

NSString *const kHapticDidChangeNotification = @"kHapticDidChangeNotification";
NSString *const kPrefsDir = @"/var/mobile/Library/Preferences";
NSString *const kDomainSpringBoard = @"com.apple.springboard";
NSString *const kDomainSounds = @"com.apple.preferences.sounds";
NSString *const kDomainAccessibility = @"com.apple.Accessibility";
NSString *const kDomainAccessibility2 = @"com.apple.accessibility";
NSString *const kSelfDomain = @"com.developlab.hapticswitcher";

static NSString *const kMappingDefaultsKey = @"HapticKeyMapping";
static NSString *const kSeededKey = @"HapticSeeded";
static NSString *const kBaselineDataKey = @"HapticBaselineData";
static NSString *const kBaselineDateKey = @"HapticBaselineDate";
static NSString *const kLogLinesKey = @"HapticLogLines";
static NSString *const kLogVersionKey = @"HapticLogVersion";

static NSString *const kNeedles[] = {@"haptic", @"vibrat", @"taptic", @"silent", @"ring"};

@implementation HapticPrefs

+ (instancetype)shared {
    static HapticPrefs *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[HapticPrefs alloc] init]; });
    return inst;
}

- (instancetype)init {
    if (self = [super init]) {
        [self seedDefaultsIfNeededClearOld];
    }
    return self;
}

// v1.7：真机 v1.6 诊断日志确认了三个真实键（与设置页状态逐一吻合）：
//   响铃 com.apple.springboard / ring-vibrate          = true
//   静音 com.apple.springboard / silent-vibrate        = false
//   系统 com.apple.preferences.sounds / effects-haptic = false
// 其它候选（VibrateOnRing=VibrateOnSilent=system-haptics=true）与设置页状态不符，全部作废。
- (void)seedDefaultsIfNeededClearOld {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud integerForKey:@"HapticSchemaVersion"] >= 4) return;

    NSDictionary *all = @{
        [NSString stringWithFormat:@"%ld", (long)HapticToggleRing]:
            @{@"domain": kDomainSpringBoard, @"key": @"ring-vibrate"},
        [NSString stringWithFormat:@"%ld", (long)HapticToggleSilent]:
            @{@"domain": kDomainSpringBoard, @"key": @"silent-vibrate"},
        [NSString stringWithFormat:@"%ld", (long)HapticToggleSystem]:
            @{@"domain": kDomainSounds, @"key": @"effects-haptic"},
    };
    [ud setObject:all forKey:kMappingDefaultsKey];
    [ud setInteger:4 forKey:@"HapticSchemaVersion"];
    [ud synchronize];
}

#pragma mark - 基础

- (BOOL)canWritePrefs {
    return access([kPrefsDir fileSystemRepresentation], W_OK) == 0;
}

- (NSString *)prefsPermissionText {
    return [self canWritePrefs] ? @"可写入（无沙盒权限正常）" : @"不可写入（缺少 no-sandbox 权限）";
}

- (NSString *)lastWriteLog {
    NSArray *lines = [self logLines];
    if (lines.count == 0) return @"暂无";
    NSInteger n = MIN((NSInteger)lines.count, 10);
    NSArray *tail = [lines subarrayWithRange:NSMakeRange(lines.count - n, n)];
    return [tail componentsJoinedByString:@"\n"];
}

- (NSArray<NSString *> *)logLines {
    NSArray *a = [[NSUserDefaults standardUserDefaults] arrayForKey:kLogLinesKey];
    return a ?: @[];
}

- (NSInteger)logLineCount {
    return (NSInteger)[self logLines].count;
}

- (NSString *)fullLogText {
    NSArray *lines = [self logLines];
    return lines.count ? [lines componentsJoinedByString:@"\n"] : @"（日志为空）";
}

- (void)clearLog {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kLogLinesKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)appendLog:(NSString *)line {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"HH:mm:ss";
    NSString *stamped = [NSString stringWithFormat:@"[%@] %@", [df stringFromDate:[NSDate date]], line];

    NSMutableArray *lines = [self logLines].mutableCopy;
    [lines addObject:stamped];
    if (lines.count > 400) {
        [lines removeObjectsInRange:NSMakeRange(0, lines.count - 400)];
    }
    [[NSUserDefaults standardUserDefaults] setObject:lines forKey:kLogLinesKey];
}

// 首次打开（或版本变化）时把版本号写进日志
- (void)noteLaunchVersion {
    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    NSString *build = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"?";
    NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:kLogVersionKey];
    if (!last) {
        [self appendLog:[NSString stringWithFormat:@"=== 触感开关 v%@ (%@) 首次启动 ===", ver, build]];
        [[NSUserDefaults standardUserDefaults] setObject:[NSString stringWithFormat:@"%@(%@)", ver, build] forKey:kLogVersionKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
    } else if (![last isEqualToString:[NSString stringWithFormat:@"%@(%@)", ver, build]]) {
        [self appendLog:[NSString stringWithFormat:@"=== 升级到 v%@ (%@)，上次 %@ ===", ver, build, last]];
        [[NSUserDefaults standardUserDefaults] setObject:[NSString stringWithFormat:@"%@(%@)", ver, build] forKey:kLogVersionKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
}

#pragma mark - 脱敏

static NSString *MaskRegex(NSString *input, NSString *pattern, NSString *tpl) {
    NSError *err = nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:&err];
    if (!re) return input;
    return [re stringByReplacingMatchesInString:input options:0 range:NSMakeRange(0, input.length) withTemplate:tpl];
}

// 复制用的日志：邮箱、UUID、长串 hex/数字、IP、手机号全部打码
- (NSString *)sanitizedLogText {
    return [self sanitizeText:[self fullLogText]];
}

- (NSString *)sanitizeText:(NSString *)raw {
    NSString *t = raw ?: @"";
    t = MaskRegex(t, @"[A-Za-z0-9._%+-]+@([A-Za-z0-9.-]+\\.[A-Za-z]{2,})", @"***@$1");
    t = MaskRegex(t, @"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}", @"********-****-****-****-************");
    t = MaskRegex(t, @"\\b[0-9A-Fa-f]{24,}\\b", @"<hex-masked>");
    t = MaskRegex(t, @"\\b[0-9A-Fa-f]{16,23}\\b", @"<hex-masked>");
    t = MaskRegex(t, @"\\b(\\d{1,3})\\.(\\d{1,3})\\.\\d{1,3}\\.\\d{1,3}\\b", @"$1.$2.*.*");
    t = MaskRegex(t, @"\\b1[3-9]\\d{9}\\b", @"1**********");
    t = MaskRegex(t, @"\\b\\d{12,}\\b", @"<num-masked>");
    return t;
}

#pragma mark - 候选键

- (NSArray<NSDictionary *> *)builtinCandidatesForToggle:(HapticToggle)toggle {
    switch (toggle) {
        case HapticToggleRing:
            return @[
                @{@"domain": kDomainSpringBoard, @"key": @"ring-vibrate"},
                @{@"domain": kDomainSpringBoard, @"key": @"VibrateOnRing"},
                @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsInRingMode"},
                @{@"domain": kDomainSpringBoard, @"key": @"HapticsInRingMode"},
                @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsInRing"},
                @{@"domain": kDomainSpringBoard, @"key": @"RingHaptics"},
                @{@"domain": kDomainSpringBoard, @"key": @"HapticOnRing"},
                @{@"domain": kDomainSpringBoard, @"key": @"RingVibration"},
                @{@"domain": kDomainSounds, @"key": @"VibrateOnRing"},
                @{@"domain": kDomainSounds, @"key": @"PlayHapticsInRingMode"},
                @{@"domain": kDomainAccessibility, @"key": @"VibrationEnabled"},
            ];
        case HapticToggleSilent:
            return @[
                @{@"domain": kDomainSpringBoard, @"key": @"silent-vibrate"},
                @{@"domain": kDomainSpringBoard, @"key": @"VibrateOnSilent"},
                @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsInSilentMode"},
                @{@"domain": kDomainSpringBoard, @"key": @"HapticsInSilentMode"},
                @{@"domain": kDomainSpringBoard, @"key": @"SilentHaptics"},
                @{@"domain": kDomainSpringBoard, @"key": @"HapticOnSilent"},
                @{@"domain": kDomainSpringBoard, @"key": @"SilentVibration"},
                @{@"domain": kDomainSounds, @"key": @"VibrateOnSilent"},
                @{@"domain": kDomainSounds, @"key": @"PlayHapticsInSilentMode"},
            ];
        case HapticToggleSystem:
            return @[
                @{@"domain": kDomainSounds, @"key": @"effects-haptic"},
                @{@"domain": kDomainSpringBoard, @"key": @"SBHapticFeedback"},
                @{@"domain": kDomainSpringBoard, @"key": @"SystemHaptics"},
                @{@"domain": kDomainSpringBoard, @"key": @"SystemHapticsEnabled"},
                @{@"domain": kDomainSpringBoard, @"key": @"PlaySystemHaptics"},
                @{@"domain": kDomainSpringBoard, @"key": @"SystemHapticFeedback"},
                @{@"domain": kDomainSpringBoard, @"key": @"HapticFeedback"},
                @{@"domain": kDomainSpringBoard, @"key": @"HapticsEnabled"},
                @{@"domain": kDomainSounds, @"key": @"SystemHaptics"},
                @{@"domain": kDomainAccessibility, @"key": @"HapticFeedbackEnabled"},
                @{@"domain": kDomainAccessibility, @"key": @"VibrationEnabled"},
                @{@"domain": kDomainAccessibility, @"key": @"ReduceMotionHaptics"},
            ];
        default:
            return @[];
    }
}

// 探测用的「大候选表」：只给「按键测试」页逐个编号用，不参与批量写入
- (NSArray<NSDictionary *> *)probeCandidatesForToggle:(HapticToggle)toggle {
    NSArray *ring = @[
        @{@"domain": kDomainSpringBoard, @"key": @"VibrateOnRing"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsInRingMode"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsOnRing"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticsInRingMode"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsInRing"},
        @{@"domain": kDomainSpringBoard, @"key": @"RingHaptics"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticOnRing"},
        @{@"domain": kDomainSpringBoard, @"key": @"RingVibration"},
        @{@"domain": kDomainSpringBoard, @"key": @"RingVibrate"},
        @{@"domain": kDomainSpringBoard, @"key": @"VibrateInRingMode"},
        @{@"domain": kDomainSpringBoard, @"key": @"VibrationOnRing"},
        @{@"domain": kDomainSounds, @"key": @"VibrateOnRing"},
        @{@"domain": kDomainSounds, @"key": @"PlayHapticsInRingMode"},
        @{@"domain": kDomainSounds, @"key": @"RingHaptics"},
    ];
    NSArray *silent = @[
        @{@"domain": kDomainSpringBoard, @"key": @"VibrateOnSilent"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsInSilentMode"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticsInSilentMode"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlayHapticsOnSilent"},
        @{@"domain": kDomainSpringBoard, @"key": @"SilentHaptics"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticOnSilent"},
        @{@"domain": kDomainSpringBoard, @"key": @"SilentVibration"},
        @{@"domain": kDomainSpringBoard, @"key": @"SilentVibrate"},
        @{@"domain": kDomainSpringBoard, @"key": @"VibrateInSilentMode"},
        @{@"domain": kDomainSpringBoard, @"key": @"VibrationOnSilent"},
        @{@"domain": kDomainSounds, @"key": @"VibrateOnSilent"},
        @{@"domain": kDomainSounds, @"key": @"PlayHapticsInSilentMode"},
        @{@"domain": kDomainSounds, @"key": @"SilentHaptics"},
    ];
    NSArray *system = @[
        @{@"domain": kDomainSpringBoard, @"key": @"SBHapticFeedback"},
        @{@"domain": kDomainSpringBoard, @"key": @"SystemHaptics"},
        @{@"domain": kDomainSpringBoard, @"key": @"SystemHapticsEnabled"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlaySystemHaptics"},
        @{@"domain": kDomainSpringBoard, @"key": @"SystemHapticFeedback"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticFeedback"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticFeedbackEnabled"},
        @{@"domain": kDomainSpringBoard, @"key": @"HapticsEnabled"},
        @{@"domain": kDomainSpringBoard, @"key": @"PlayHaptics"},
        @{@"domain": kDomainSpringBoard, @"key": @"TapticEngineEnabled"},
        @{@"domain": kDomainSounds, @"key": @"SystemHaptics"},
        @{@"domain": kDomainAccessibility, @"key": @"HapticFeedbackEnabled"},
        @{@"domain": kDomainAccessibility, @"key": @"VibrationEnabled"},
    ];
    switch (toggle) {
        case HapticToggleRing: return ring;
        case HapticToggleSilent: return silent;
        case HapticToggleSystem: return system;
        default: return @[];
    }
}

- (NSMutableDictionary *)allMappings {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kMappingDefaultsKey];
    return d ? d.mutableCopy : [NSMutableDictionary dictionary];
}

// v1.8：三个键写死，不再依赖学习/校准结果
- (NSDictionary *)fixedMappingForToggle:(HapticToggle)toggle {
    NSArray *fixed = @[
        @{@"domain": kDomainSpringBoard, @"key": @"ring-vibrate"},
        @{@"domain": kDomainSpringBoard, @"key": @"silent-vibrate"},
        @{@"domain": kDomainSounds,      @"key": @"effects-haptic"},
    ];
    if (toggle < 0 || toggle >= HapticToggleCount) return nil;
    return fixed[toggle];
}

- (NSDictionary *)learnedMappingForToggle:(HapticToggle)toggle {
    return [self fixedMappingForToggle:toggle];
}

- (void)setLearnedMapping:(NSDictionary *)mapping forToggle:(HapticToggle)toggle {
    NSMutableDictionary *all = [self allMappings];
    NSString *k = [NSString stringWithFormat:@"%ld", (long)toggle];
    if (mapping) {
        all[k] = mapping;
    } else {
        [all removeObjectForKey:k];
    }
    [[NSUserDefaults standardUserDefaults] setObject:all forKey:kMappingDefaultsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:kHapticDidChangeNotification object:nil];
}

- (void)clearAllMappings {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kMappingDefaultsKey];
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kSeededKey]; // 不要重新播种
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:kHapticDidChangeNotification object:nil];
}

- (NSInteger)learnedCount {
    NSInteger n = 0;
    for (NSInteger i = 0; i < HapticToggleCount; i++) {
        if ([self learnedMappingForToggle:(HapticToggle)i]) n++;
    }
    return n;
}

- (NSDictionary *)effectiveMappingForToggle:(HapticToggle)toggle {
    NSDictionary *learned = [self learnedMappingForToggle:toggle];
    if (learned) return learned;
    return [self builtinCandidatesForToggle:toggle].firstObject;
}

- (NSString *)mappingTextForToggle:(HapticToggle)toggle {
    NSDictionary *learned = [self learnedMappingForToggle:toggle];
    if (learned) return [NSString stringWithFormat:@"%@ · %@", learned[@"domain"], learned[@"key"]];
    return @"未校准（用候选键）";
}

- (NSString *)mappingSummaryText {
    return @"固定键 3/3（不可改）";
}

#pragma mark - CFPreferences 封装

static id ReadDomainValue(NSString *domain, NSString *key) {
    CFStringRef app = (__bridge CFStringRef)domain;
    CFStringRef k = (__bridge CFStringRef)key;
    CFPropertyListRef v = CFPreferencesCopyAppValue(k, app);
    if (v) return (__bridge_transfer id)v;
    NSArray *keys = @[key];
    NSDictionary *d = (__bridge_transfer NSDictionary *)CFPreferencesCopyMultiple(
        (__bridge CFArrayRef)keys, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (d[key]) return d[key];
    d = (__bridge_transfer NSDictionary *)CFPreferencesCopyMultiple(
        (__bridge CFArrayRef)keys, app, kCFPreferencesAnyUser, kCFPreferencesAnyHost);
    return d[key];
}

static NSDictionary *CopyDomain(NSString *domain) {
    CFStringRef app = (__bridge CFStringRef)domain;
    NSDictionary *cur = (__bridge_transfer NSDictionary *)CFPreferencesCopyMultiple(
        NULL, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSDictionary *any = (__bridge_transfer NSDictionary *)CFPreferencesCopyMultiple(
        NULL, app, kCFPreferencesAnyUser, kCFPreferencesAnyHost);
    NSMutableDictionary *merged = [NSMutableDictionary dictionary];
    if (cur) [merged addEntriesFromDictionary:cur];
    if (any) [merged addEntriesFromDictionary:any];
    return merged;
}

- (NSArray<NSString *> *)allPreferenceDomains {
    static NSArray *cached = nil;
    if (cached) return cached;
    NSMutableArray *arr = [NSMutableArray arrayWithObjects:kDomainSpringBoard, kDomainSounds,
                           kDomainAccessibility, kDomainAccessibility2, nil];
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:kPrefsDir error:NULL];
    for (NSString *f in files) {
        if (![f hasSuffix:@".plist"]) continue;
        NSString *domain = [f stringByDeletingPathExtension];
        if ([domain isEqualToString:kSelfDomain]) continue;
        if (![arr containsObject:domain]) [arr addObject:domain];
    }
    cached = arr;
    return arr;
}

static BOOL IsScalar(id v) {
    return [v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]];
}

- (NSDictionary *)infoForCandidate:(NSDictionary *)cand {
    NSString *domain = cand[@"domain"];
    NSString *key = cand[@"key"];
    id v = ReadDomainValue(domain, key);
    if (!v) {
        return @{@"domain": domain, @"key": key, @"exists": @NO, @"value": @""};
    }
    NSString *desc = [v isKindOfClass:[NSNumber class]]
        ? ([v boolValue] ? @"true" : @"false")
        : [v description];
    return @{@"domain": domain, @"key": key, @"exists": @YES, @"value": desc};
}

#pragma mark - 读取

- (BOOL)readBoolForToggle:(HapticToggle)toggle {
    NSDictionary *learned = [self learnedMappingForToggle:toggle];
    if (learned) {
        id v = ReadDomainValue(learned[@"domain"], learned[@"key"]);
        if ([v isKindOfClass:[NSNumber class]]) return [v boolValue];
        if ([v isKindOfClass:[NSString class]]) return ([v boolValue] || [v isEqualToString:@"1"]);
        return YES;
    }
    // 未校准：优先用本机真实存在的候选键
    for (NSDictionary *cand in [self builtinCandidatesForToggle:toggle]) {
        id v = ReadDomainValue(cand[@"domain"], cand[@"key"]);
        if ([v isKindOfClass:[NSNumber class]]) return [v boolValue];
        if ([v isKindOfClass:[NSString class]]) return ([v boolValue] || [v isEqualToString:@"1"]);
    }
    return YES;
}

#pragma mark - 写入

- (BOOL)setValue:(BOOL)value domain:(NSString *)domain key:(NSString *)key {
    CFStringRef app = (__bridge CFStringRef)domain;
    CFStringRef k = (__bridge CFStringRef)key;
    CFBooleanRef b = value ? kCFBooleanTrue : kCFBooleanFalse;

    CFPreferencesSetAppValue(k, b, app);
    BOOL synced = CFPreferencesAppSynchronize(app);
    id v = ReadDomainValue(domain, key);
    if ([v isKindOfClass:[NSNumber class]] && [v boolValue] == value) {
        [self appendLog:[NSString stringWithFormat:@"cfprefs OK %@.%@=%d sync=%d", domain, key, value, synced]];
        return YES;
    }

    NSString *path = [kPrefsDir stringByAppendingPathComponent:[domain stringByAppendingString:@".plist"]];
    NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithContentsOfFile:path];
    if (!plist) plist = [NSMutableDictionary dictionary];
    plist[key] = @(value);
    BOOL wrote = [plist writeToFile:path atomically:YES];
    [self appendLog:[NSString stringWithFormat:@"file %@.%@=%d wrote=%d", domain, key, value, wrote]];
    if (!wrote) return NO;

    CFPreferencesSetAppValue(k, b, app);
    CFPreferencesAppSynchronize(app);
    return YES;
}

- (void)postChangeNotifications {
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    for (NSString *n in @[@"com.apple.SpringBoard/Prefs",
                          @"com.apple.springboard/Prefs",
                          @"com.apple.prefsChanged",
                          @"com.apple.springboard.prefsChanged"]) {
        CFNotificationCenterPostNotification(center, (__bridge CFStringRef)n, NULL, NULL, true);
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:kHapticDidChangeNotification object:nil];
}

- (BOOL)writeSingleValue:(BOOL)value domain:(NSString *)domain key:(NSString *)key {
    if (![self canWritePrefs]) return NO;
    BOOL ok = [self setValue:value domain:domain key:key];
    [self postChangeNotifications];
    return ok;
}

- (NSString *)stateReport {
    NSMutableArray *parts = [NSMutableArray array];
    NSArray *names = @[@"响铃", @"静音", @"系统"];
    for (NSInteger i = 0; i < HapticToggleCount; i++) {
        NSDictionary *m = [self learnedMappingForToggle:(HapticToggle)i];
        NSString *domain = m[@"domain"], *key = m[@"key"];
        id cf = ReadDomainValue(domain, key);
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:
                              [kPrefsDir stringByAppendingPathComponent:[domain stringByAppendingString:@".plist"]]];
        id fv = disk[key];
        CFPropertyListRef hv = CFPreferencesCopyValue((__bridge CFStringRef)key,
                                                      (__bridge CFStringRef)domain,
                                                      kCFPreferencesCurrentUser, kCFPreferencesCurrentHost);
        NSString *hs = hv ? ([((__bridge NSNumber *)hv) boolValue] ? @"1" : @"0") : @"-";
        if (hv) CFRelease(hv);
        [parts addObject:[NSString stringWithFormat:@"%@ cf=%@ file=%@ host=%@",
                          names[i],
                          [cf isKindOfClass:[NSNumber class]] ? ([cf boolValue] ? @"1" : @"0") : @"-",
                          [fv isKindOfClass:[NSNumber class]] ? ([fv boolValue] ? @"1" : @"0") : @"-",
                          hs]];
    }
    NSString *s = [NSString stringWithFormat:@"%@ | uid=%d", [parts componentsJoinedByString:@" / "], (int)getuid()];
    [self appendLog:[NSString stringWithFormat:@"自检 %@", s]];
    return s;
}

- (BOOL)reloadCFPrefsD {
    const char *paths[] = {"/usr/bin/killall", "/bin/killall", "/usr/local/bin/killall"};
    for (int i = 0; i < 3; i++) {
        if (access(paths[i], X_OK) != 0) continue;
        pid_t pid = 0;
        char *argv[] = {(char *)paths[i], (char *)"-9", (char *)"cfprefsd", NULL};
        int r = posix_spawn(&pid, paths[i], NULL, NULL, argv, NULL);
        if (r == 0) return YES;
    }
    return NO;
}

// v2.7：给快捷指令用的「带诊断码」写入。后台拉起时进程随时可能被挂起，
// 所以每一步都同步落盘 + 回读校验，返回明确状态码，屏幕上就能看到结果。
- (NSString *)writeBoolDetailed:(BOOL)value forToggle:(HapticToggle)toggle {
    // 快捷指令由系统守护进程拉起，进程可能是 root：root 的 CFPreferences 写的是 /var/root 那份，
    // Settings / SpringBoard 看的是 mobile(501) 那份，所以先降权到 mobile 再写。
    uid_t u0 = getuid();
    int dropped = -1;
    if (u0 == 0) {
        setgid(501);
        dropped = setuid(501);
    }
    [self appendLog:[NSString stringWithFormat:@"intent uid %d→%d drop=%d euid=%d",
                      (int)u0, (int)getuid(), dropped, (int)geteuid()]];

    BOOL perm = [self canWritePrefs];
    NSDictionary *m = [self learnedMappingForToggle:toggle];
    if (!m) {
        [self appendLog:@"intent FAIL-nokey 没有键映射"];
        return @"FAIL-nokey";
    }
    NSString *domain = m[@"domain"];
    NSString *key = m[@"key"];
    CFStringRef app = (__bridge CFStringRef)domain;
    CFStringRef k = (__bridge CFStringRef)key;
    CFBooleanRef b = value ? kCFBooleanTrue : kCFBooleanFalse;
    NSString *path = [kPrefsDir stringByAppendingPathComponent:[domain stringByAppendingString:@".plist"]];

    // 第一步：cfprefsd（Settings / SpringBoard 读的就是这份缓存）
    CFPreferencesSetAppValue(k, b, app);
    BOOL synced = CFPreferencesAppSynchronize(app);
    // 有些设置面板读的是 byHost 那一层，顺手一起写，避免「写进了 anyHost 但界面读 byHost」
    CFPreferencesSetValue(k, b, app, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost);
    BOOL syncedHost = CFPreferencesAppSynchronize(app);
    usleep(200000);
    id v = ReadDomainValue(domain, key);
    BOOL cfOK = [v isKindOfClass:[NSNumber class]] && [v boolValue] == value;

    // 第二步：磁盘上那份 plist 的真实值（不靠缓存，直接读文件）
    BOOL fileOK = NO;
    NSDictionary *onDisk = [NSDictionary dictionaryWithContentsOfFile:path];
    id fv = onDisk[key];
    if (fv) fileOK = ([fv isKindOfClass:[NSNumber class]] ? [fv boolValue] : [fv isEqual:@YES]) == value;

    if (!fileOK) {
        NSMutableDictionary *plist = onDisk ? onDisk.mutableCopy : [NSMutableDictionary dictionary];
        plist[key] = @(value);
        BOOL wrote = [plist writeToFile:path atomically:YES];
        if (wrote) chown([path fileSystemRepresentation], 501, 501);
        NSDictionary *re = [NSDictionary dictionaryWithContentsOfFile:path];
        id rv = re[key];
        fileOK = rv && (([rv isKindOfClass:[NSNumber class]] ? [rv boolValue] : [rv isEqual:@YES]) == value);
        [self appendLog:[NSString stringWithFormat:@"intent 磁盘补写 %@.%@=%d wrote=%d file=%d", domain, key, value, wrote, fileOK]];
        if (wrote) {
            // plist 已经是新值了，但 cfprefsd 缓存里可能还是旧的（后台进程的写入经常只落在它自己的影子层）。
            // 重启 cfprefsd 让所有客户端（SpringBoard / 设置）重新从磁盘读一次。
            BOOL reloaded = [self reloadCFPrefsD];
            [self appendLog:[NSString stringWithFormat:@"intent cfprefsd 重载=%d", reloaded]];
            usleep(250000);
            CFPreferencesSetAppValue(k, b, app);
            CFPreferencesAppSynchronize(app);
        }
    }

    [self appendLog:[NSString stringWithFormat:@"intent cf=%@ sync=%d host=%d file=%d perm=%d",
                      cfOK ? @"OK" : @"NO", synced, syncedHost, fileOK, perm]];

    [self postChangeNotifications];
    usleep(250000);

    if (fileOK) return cfOK ? @"OK-cf" : @"OK-file";
    return perm ? @"FAIL-readback" : @"FAIL-perm";
}

- (BOOL)writeBool:(BOOL)value forToggle:(HapticToggle)toggle error:(NSString **)error {
    if (![self canWritePrefs]) {
        if (error) *error = @"没有 /var/mobile/Library/Preferences 写权限，必须用 TrollStore 安装（需要 no-sandbox 权限）";
        return NO;
    }

    // v1.7：三个键都已由真机日志确认，直接写单个键，不再批量污染
    NSDictionary *learned = [self learnedMappingForToggle:toggle];
    if (learned) {
        BOOL ok = [self setValue:value domain:learned[@"domain"] key:learned[@"key"]];
        [self postChangeNotifications];
        if (!ok && error) *error = [NSString stringWithFormat:@"写入 %@.%@ 被拒绝", learned[@"domain"], learned[@"key"]];
        return ok;
    }

    // 兜底（理论上不会走到）：批量写内置候选
    BOOL anyOK = NO;
    for (NSDictionary *cand in [self builtinCandidatesForToggle:toggle]) {
        if ([self setValue:value domain:cand[@"domain"] key:cand[@"key"]]) anyOK = YES;
    }
    [self postChangeNotifications];
    if (!anyOK && error) *error = @"写入失败：cfprefsd 与 plist 都拒绝写入";
    return anyOK;
}

#pragma mark - 学习会话

- (void)beginLearningSession {
    [self beginLearningSessionForToggle:-1];
}

- (void)beginLearningSessionForToggle:(NSInteger)toggle {
    [self takeBaselineSnapshot:NULL];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:YES forKey:@"HapticLearningActive"];
    [ud setInteger:toggle forKey:@"HapticLearningToggle"];
    [ud synchronize];
}

- (NSInteger)learningToggle {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"HapticLearningToggle"];
}

- (BOOL)isLearningSessionActive {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"HapticLearningActive"];
}

- (void)endLearningSession {
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"HapticLearningActive"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

// 按键名猜它属于哪个开关，猜不到返回 -1
+ (NSInteger)suggestedToggleForKey:(NSString *)key {
    NSString *l = key.lowercaseString;
    if ([l containsString:@"silent"]) return HapticToggleSilent;
    if ([l containsString:@"ring"]) return HapticToggleRing;
    if ([l containsString:@"system"] || [l containsString:@"haptic"] || [l containsString:@"taptic"]) return HapticToggleSystem;
    return -1;
}

#pragma mark - 扫描

- (NSArray<NSDictionary *> *)scanCandidateKeys {
    NSMutableArray *out = [NSMutableArray array];
    NSInteger needleCount = sizeof(kNeedles) / sizeof(kNeedles[0]);
    for (NSString *domain in [self allPreferenceDomains]) {
        NSDictionary *d = CopyDomain(domain);
        for (NSString *key in d) {
            NSString *lower = key.lowercaseString;
            BOOL hit = NO;
            for (NSInteger i = 0; i < needleCount; i++) {
                if ([lower containsString:kNeedles[i]]) { hit = YES; break; }
            }
            if (!hit) continue;
            id v = d[key];
            if (!IsScalar(v)) continue;
            NSString *desc = [v isKindOfClass:[NSNumber class]]
                ? ([v boolValue] ? @"true" : @"false")
                : [v description];
            [out addObject:@{@"domain": domain, @"key": key, @"value": desc}];
        }
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"key"] compare:b[@"key"]];
    }];
    return out;
}

#pragma mark - 快照 / 差异

- (BOOL)takeBaselineSnapshot:(NSString **)error {
    @autoreleasepool {
        NSMutableDictionary *snap = [NSMutableDictionary dictionary];
        for (NSString *domain in [self allPreferenceDomains]) {
            NSDictionary *d = CopyDomain(domain);
            if (d.count) snap[domain] = d;
        }
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:snap
                                                                 format:NSPropertyListBinaryFormat_v1_0
                                                                options:0
                                                                  error:nil];
        if (!data) {
            if (error) *error = @"快照序列化失败";
            return NO;
        }
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setObject:data forKey:kBaselineDataKey];
        [ud setObject:[NSDate date] forKey:kBaselineDateKey];
        [ud synchronize];
        [self appendLog:[NSString stringWithFormat:@"baseline %lu domains", (unsigned long)snap.count]];
        return YES;
    }
}

- (NSDate *)baselineDate {
    return [[NSUserDefaults standardUserDefaults] objectForKey:kBaselineDateKey];
}

static int KeyPriority(NSString *key) {
    NSString *l = key.lowercaseString;
    if ([l containsString:@"haptic"]) return 0;
    if ([l containsString:@"vibrat"]) return 1;
    if ([l containsString:@"taptic"]) return 2;
    return 3;
}

- (void)saveDiffReport:(NSArray<NSDictionary *> *)diffs {
    NSMutableString *t = [NSMutableString string];
    for (NSDictionary *d in diffs) {
        [t appendFormat:@"%@ | %@ | %@ -> %@\n", d[@"domain"], d[@"key"], d[@"old"], d[@"new"]];
    }
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:t forKey:@"HapticLastDiffReport"];
    [ud setObject:[NSDate date] forKey:@"HapticLastDiffDate"];
    [ud synchronize];
}

- (NSString *)lastDiffReport {
    return [[NSUserDefaults standardUserDefaults] stringForKey:@"HapticLastDiffReport"] ?: @"（还没有学习记录）";
}

- (NSDate *)lastDiffDate {
    return [[NSUserDefaults standardUserDefaults] objectForKey:@"HapticLastDiffDate"];
}

- (NSString *)buildLogText {
    NSMutableString *t = [NSMutableString string];
    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    UIDevice *dev = [UIDevice currentDevice];
    [t appendString:@"=== 触感开关 诊断日志 ===\n"];
    [t appendFormat:@"版本: %@\n系统: %@ %@\n机型: %@\n", ver, dev.systemName, dev.systemVersion, dev.model];
    [t appendFormat:@"写入权限: %@\n", [self prefsPermissionText]];
    [t appendFormat:@"映射: 响铃=%@ | 静音=%@ | 系统=%@\n", [self mappingTextForToggle:HapticToggleRing],
        [self mappingTextForToggle:HapticToggleSilent], [self mappingTextForToggle:HapticToggleSystem]];
    [t appendString:@"\n--- 最近一次学习差异（原始） ---\n"];
    [t appendString:[self lastDiffReport]];
    [t appendString:@"\n--- 候选键实况（有/无 + 当前值） ---\n"];
    NSArray *names = @[@"响铃", @"静音", @"系统"];
    for (NSInteger ti = 0; ti < HapticToggleCount; ti++) {
        [t appendFormat:@"[%@]\n", names[ti]];
        for (NSDictionary *c in [self probeCandidatesForToggle:(HapticToggle)ti]) {
            NSDictionary *info = [self infoForCandidate:c];
            [t appendFormat:@"  %@ %@%@ = %@\n", [info[@"exists"] boolValue] ? @"有" : @"无", c[@"key"],
                [c[@"domain"] isEqualToString:kDomainSpringBoard] ? @"" : [NSString stringWithFormat:@"(%@)", c[@"domain"]],
                info[@"value"]];
        }
    }
    [t appendString:@"\n--- 本机相关键（键名含 haptic/vibrat/taptic/silent/ring） ---\n"];
    for (NSDictionary *c in [self scanCandidateKeys]) {
        [t appendFormat:@"%@ | %@ = %@\n", c[@"domain"], c[@"key"], c[@"value"]];
    }
    [t appendString:@"\n--- 写入日志 ---\n"];
    [t appendString:[self lastWriteLog]];
    [t appendString:@"\n=== 结束 ===\n"];
    return t;
}

- (NSArray<NSDictionary *> *)analyzeDiff {
    NSData *data = [[NSUserDefaults standardUserDefaults] objectForKey:kBaselineDataKey];
    if (!data) return @[];
    NSDictionary *old = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![old isKindOfClass:[NSDictionary class]]) return @[];

    NSMutableArray *changes = [NSMutableArray array];
    NSMutableArray *domains = [NSMutableArray arrayWithArray:old.allKeys];
    for (NSString *d in [self allPreferenceDomains]) {
        if (![domains containsObject:d]) [domains addObject:d];
    }

    for (NSString *domain in domains) {
        if ([domain isEqualToString:kSelfDomain]) continue;
        NSDictionary *oldD = old[domain] ?: @{};
        NSDictionary *newD = CopyDomain(domain);
        NSMutableSet *keys = [NSMutableSet setWithArray:oldD.allKeys];
        [keys addObjectsFromArray:newD.allKeys];
        for (NSString *key in keys) {
            id o = oldD[key];
            id n = newD[key];
            if (!o && !n) continue;
            if ([o isEqual:n]) continue;
            // 只看布尔/数字/字符串这类标量，跳过日期、二进制等噪音
            if (!(o == nil || IsScalar(o))) continue;
            if (!(n == nil || IsScalar(n))) continue;
            NSString *os = o ? ([o isKindOfClass:[NSNumber class]] ? ([o boolValue] ? @"true" : @"false") : [o description]) : @"—";
            NSString *ns = n ? ([n isKindOfClass:[NSNumber class]] ? ([n boolValue] ? @"true" : @"false") : [n description]) : @"—";
            if ([os isEqualToString:ns]) continue;
            [changes addObject:@{
                @"domain": domain,
                @"key": key,
                @"old": os,
                @"new": ns,
            }];
        }
    }
    [changes sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        int pa = KeyPriority(a[@"key"]), pb = KeyPriority(b[@"key"]);
        if (pa != pb) return pa < pb ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"key"] compare:b[@"key"]];
    }];
    [self appendLog:[NSString stringWithFormat:@"diff %lu changes", (unsigned long)changes.count]];
    return changes;
}

@end