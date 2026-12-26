#import <Foundation/Foundation.h>

/// 读当前「生效的」静音状态：1 静音 / 0 响铃 / -1 取不到
int HMSilentGet(NSString **detail);

/// 设置静音。返回 0 成功；-1 类不存在 / -2 单例取不到 / -3 没有可用的 set 方法
/// -4 调用返回失败 / -5 回读不一致
int HMSilentSet(int silent, NSString **detail);

/// 诊断串：类/实例/方法表(含关键词一条条列)/当前值
NSString *HMSilentDiagnostics(void);

/// 只查类与方法表，绝不触发 XPC（安全，任何线程可调）
NSString *HMSilentQuickReport(void);

/// 探针：attributeForKey:@"SilentMode"、getActiveCategoryMuted:、currentRouteHasVolumeControl
NSString *HMSilentProbe(void);
