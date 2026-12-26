#import <Foundation/Foundation.h>

/// 给 Swift App Intent 用的 C 入口
/// target: 0 响铃 / 1 静音 / 2 系统
/// state : 0 关 / 1 开 / 2 切换
/// 返回 1 成功，0 失败
int HapticBridgeApply(int target, int state);

/// 带诊断码版本：code 里回填 OK-cf / OK-file / FAIL-xxx
int HapticBridgeApplyEx(int target, int state, char *code, int codeLen);

/// 三个键的三种来源实况（cfprefsd / 磁盘 / byHost），写入 buf
int HapticBridgeState(char *buf, int buflen);

/// 往 App 日志里写一行（快捷指令上下文用）
void HapticBridgeLog(const char *msg);

/// 静音 / 响铃（走 AVSystemController → mediaserverd，不写 plist）
/// 返回 1 静音 / 0 响铃 / -1 取不到
int HapticBridgeSilentGet(void);

/// 设置静音：0 成功；-1 无类 / -3 无方法 / -4 被拒 / -5 回读不一致
/// code 里回填 OK-silent / FAIL-noclass / FAIL-noset / FAIL-reject / FAIL-readback
int HapticBridgeSilentSet(int silent, char *code, int codeLen);

/// 静音诊断（类/实例/方法清单/当前值）写入 buf
int HapticBridgeSilentReport(char *buf, int buflen);

/// 睡眠联动·关振动：把「响铃模式 触感反馈」「静音模式 触感反馈」都写 0，
/// 并把写之前的值记进 NSUserDefaults（只记第一次，重复调用不会覆盖原值）
/// 返回 1 成功 / 0 失败；code 回填 OK-sleep / FAIL-ring / FAIL-silent
int HapticBridgeSleepMuteVibration(char *code, int codeLen);

/// 睡眠联动·恢复振动：把上次记下的原值写回去；没有记录则两个都恢复成 1（开）
/// 返回 1 成功 / 0 失败；code 回填 OK-restore / FAIL-ring / FAIL-silent / OK-restore-default
int HapticBridgeSleepRestoreVibration(char *code, int codeLen);
