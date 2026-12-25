#import <Foundation/Foundation.h>

/// 处理「快捷指令 → 打开 URL」发过来的命令
/// 支持：
///   hapticsw://all/on           三个全开
///   hapticsw://all/off          三个全关
///   hapticsw://ring/on          响铃触感开（off / toggle 同理）
///   hapticsw://silent/toggle    静音触感翻转
///   hapticsw://system/off       系统触感关
///   hapticsw://set?ring=1&silent=0&system=toggle
@interface SchemeHandler : NSObject

/// 返回是否有至少一个开关被成功写入
+ (BOOL)handleURL:(NSURL *)url;

@end