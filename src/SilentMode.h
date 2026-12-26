#import <Foundation/Foundation.h>

/// 读当前「生效的」静音状态：1 静音 / 0 响铃 / -1 取不到
/// 走私有 AVSystemController（XPC 到 mediaserverd），不是写 plist。
int HMSilentGet(NSString **detail);

/// 设置静音状态。返回 0 成功，负数为错误码：
///  -1 类不存在   -2 单例取不到   -3 没有 set 方法
///  -4 调用失败/被拒   -5 回读不一致
int HMSilentSet(int silent, NSString **detail);

/// 诊断串：类是否存在、实例是否拿到、所有含 "ilent" 的方法及类型编码、当前值
NSString *HMSilentDiagnostics(void);
/// 只查类与方法表，绝不触发 XPC（安全，可在任何线程调）
NSString *HMSilentQuickReport(void);
