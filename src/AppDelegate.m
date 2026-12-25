#import "AppDelegate.h"
#import "MainViewController.h"
#import "HapticPrefs.h"
#import "SchemeHandler.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [[HapticPrefs shared] noteLaunchVersion];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    MainViewController *main = [[MainViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:main];
    nav.navigationBar.prefersLargeTitles = NO;
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];

    // 快捷指令「打开 URL」冷启动进来的情况
    NSURL *launchURL = launchOptions[UIApplicationLaunchOptionsURLKey];
    if ([launchURL isKindOfClass:[NSURL class]]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[HapticPrefs shared] appendLog:[NSString stringWithFormat:@"快捷指令 冷启动 URL: %@", launchURL.absoluteString]];
            [SchemeHandler handleURL:launchURL];
        });
    }
    return YES;
}

// 无 scene 的 App 走这里
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if ([[url.scheme lowercaseString] isEqualToString:@"hapticsw"]) {
        BOOL ok = [SchemeHandler handleURL:url];
        [[HapticPrefs shared] appendLog:[NSString stringWithFormat:@"快捷指令 URL: %@ → %@",
                                         url.absoluteString, ok ? @"已写入" : @"未生效"]];
        return ok;
    }
    return NO;
}

@end