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
