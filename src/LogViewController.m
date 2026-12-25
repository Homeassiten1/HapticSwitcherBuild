#import "LogViewController.h"
#import "HapticPrefs.h"

@interface LogViewController ()
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) NSString *logText;
@end

@implementation LogViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"日志";
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.alwaysBounceVertical = YES;
    self.textView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.textView.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.textView];

    UIStackView *bar = [[UIStackView alloc] init];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.distribution = UIStackViewDistributionFillEqually;
    bar.spacing = 10;
    bar.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    [copy setTitle:@"复制全部" forState:UIControlStateNormal];
    copy.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    copy.backgroundColor = UIColor.systemBlueColor;
    [copy setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    copy.layer.cornerRadius = 10;
    [copy addTarget:self action:@selector(onCopy) forControlEvents:UIControlEventTouchUpInside];

    UIButton *share = [UIButton buttonWithType:UIButtonTypeSystem];
    [share setTitle:@"分享/存文件" forState:UIControlStateNormal];
    share.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    share.backgroundColor = [UIColor systemBlueColor];
    [share setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    share.layer.cornerRadius = 10;
    [share addTarget:self action:@selector(onShare:) forControlEvents:UIControlEventTouchUpInside];

    [bar addArrangedSubview:copy];
    [bar addArrangedSubview:share];
    [self.view addSubview:bar];

    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-8],

        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8],
        [bar.heightAnchor constraintEqualToConstant:46],
    ]];

    [self reloadText];
}

- (void)reloadText {
    self.textView.text = @"正在整理日志…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *text = [[HapticPrefs shared] buildLogText];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.logText = text;
            self.textView.text = text;
        });
    });
}

- (void)onCopy {
    if (!self.logText) { self.logText = self.textView.text; }
    HapticPrefs *prefs = [HapticPrefs shared];
    NSString *safe = [prefs sanitizeText:self.logText];
    [UIPasteboard generalPasteboard].string = safe;
    NSInteger n = [prefs logLineCount];
    [prefs clearLog];
    [self reloadText];
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"已复制并清空"
                         message:[NSString stringWithFormat:@"%lu 字符已复制（邮箱/UUID/长串数字/IP/手机号已打码），写入日志的 %ld 行已清空；候选键实况与学习差异仍然保留，因为它们是实时的。",
                                  (unsigned long)safe.length, (long)n]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)onShare:(UIButton *)sender {
    if (!self.logText) { self.logText = self.textView.text; }
    self.logText = [[HapticPrefs shared] sanitizeText:self.logText];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HapticSwitcher_log.txt"];
    [self.logText writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    UIActivityViewController *ac = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sender;
        ac.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

@end