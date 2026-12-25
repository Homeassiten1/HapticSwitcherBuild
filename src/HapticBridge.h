#import <Foundation/Foundation.h>

/// 给 Swift App Intent 用的 C 入口
/// target: 0 响铃 / 1 静音 / 2 系统
/// state : 0 关 / 1 开 / 2 切换
/// 返回 1 成功，0 失败
int HapticBridgeApply(int target, int state);
