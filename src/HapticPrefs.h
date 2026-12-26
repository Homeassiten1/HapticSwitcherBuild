#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, HapticToggle) {
    HapticToggleRing = 0,
    HapticToggleSilent = 1,
    HapticToggleSystem = 2,
    HapticToggleCount = 3
};

extern NSString *const kHapticDidChangeNotification;

@interface HapticPrefs : NSObject

+ (instancetype)shared;

// 权限与状态
- (BOOL)canWritePrefs;
- (NSString *)prefsPermissionText;
- (NSString *)lastWriteLog;
- (NSArray<NSString *> *)logLines;
- (NSInteger)logLineCount;
- (NSString *)fullLogText;
- (void)clearLog;
- (void)appendLog:(NSString *)line;
- (void)noteLaunchVersion;
- (NSString *)sanitizedLogText;
- (NSString *)sanitizeText:(NSString *)raw;

// 键名映射
- (NSDictionary *)fixedMappingForToggle:(HapticToggle)toggle;     // 写死的三个键 {domain, key}
- (NSDictionary *)learnedMappingForToggle:(HapticToggle)toggle;   // 兼容旧调用，返回固定键
- (void)setLearnedMapping:(NSDictionary *)mapping forToggle:(HapticToggle)toggle;
- (void)clearAllMappings;
- (NSInteger)learnedCount;
- (NSDictionary *)effectiveMappingForToggle:(HapticToggle)toggle;
- (NSString *)mappingTextForToggle:(HapticToggle)toggle;
- (NSString *)mappingSummaryText;
- (NSArray<NSDictionary *> *)builtinCandidatesForToggle:(HapticToggle)toggle;
- (NSArray<NSDictionary *> *)probeCandidatesForToggle:(HapticToggle)toggle;

// 候选键实况（存在? 当前值?）
- (NSDictionary *)infoForCandidate:(NSDictionary *)cand;

// 读写
- (BOOL)readBoolForToggle:(HapticToggle)toggle;
- (BOOL)writeBool:(BOOL)value forToggle:(HapticToggle)toggle error:(NSString **)error;
- (NSString *)writeBoolDetailed:(BOOL)value forToggle:(HapticToggle)toggle;   // 返回诊断码：OK-cf / OK-file / FAIL-perm / FAIL-file / FAIL-readback
- (NSString *)stateReport;
- (BOOL)reloadCFPrefsD;   // 直接改完 plist 后让 cfprefsd 重读磁盘   // 三键的 cfprefsd / 磁盘 / byHost 三种来源实况，给「触感自检」用
- (BOOL)writeSingleValue:(BOOL)value domain:(NSString *)domain key:(NSString *)key;

// 扫描 / 学习
- (void)beginLearningSession;
- (void)beginLearningSessionForToggle:(NSInteger)toggle;
- (NSInteger)learningToggle;
- (BOOL)isLearningSessionActive;
- (void)endLearningSession;
+ (NSInteger)suggestedToggleForKey:(NSString *)key;
- (NSArray<NSDictionary *> *)scanCandidateKeys;
- (BOOL)takeBaselineSnapshot:(NSString **)error;
- (NSDate *)baselineDate;
- (NSArray<NSDictionary *> *)analyzeDiff;
- (void)saveDiffReport:(NSArray<NSDictionary *> *)diffs;
- (NSString *)lastDiffReport;
- (NSDate *)lastDiffDate;
- (NSString *)buildLogText;

@end