#import <Foundation/Foundation.h>

/// 读当前静音状态：1 静音 / 0 响铃 / -1 取不到
int HMSilentGet(NSString **detail);

/// 设置静音。返回 0 成功；-2 类不存在 / -3 没有任何可写入口 / -4 调用返回失败 / -5 回读不一致
int HMSilentSet(int silent, NSString **detail);

/// 音频探针：播一段 0.3 秒无声 system sound，静音时 completion 会立刻回调。
/// 1 静音 / 0 响铃 / -1 探测失败（独立于任何私有 API 的客观判据）
int HMSilentAudioProbe(void);

/// 诊断串：状态 + 各候选入口
NSString *HMSilentDiagnostics(void);

/// 只查类与方法表 + 各候选 API 存在性，不写任何东西（安全，任何线程可调）
NSString *HMSilentQuickReport(void);

/// 探针：候选 API 存在性 + MXSessionManager + ToneLibrary + notify + 音频探针
NSString *HMSilentProbe(void);