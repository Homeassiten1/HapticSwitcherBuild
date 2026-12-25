#import "ProbeViewController.h"
#import "HapticPrefs.h"

#define kLearnKeyCount 10

@interface ProbeKeyCell : UITableViewCell
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UIButton *learnButton;
@property (nonatomic, strong) UISwitch *sw;
@end

@implementation ProbeKeyCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        _badge = [[UILabel alloc] init];
        _badge.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightBold];
        _badge.textColor = UIColor.labelColor;

        _learnButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_learnButton setTitle:@"学习" forState:UIControlStateNormal];
        _learnButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _learnButton.layer.cornerRadius = 7;
        _learnButton.layer.borderWidth = 1;
        _learnButton.layer.borderColor = UIColor.systemBlueColor.CGColor;
        _learnButton.backgroundColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.10];

        _sw = [[UISwitch alloc] initWithFrame:CGRectZero];

        for (UIView *v in @[_badge, _learnButton, _sw]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [self.contentView addSubview:v];
        }

        [NSLayoutConstraint activateConstraints:@[
            [_badge.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_badge.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_badge.widthAnchor constraintEqualToConstant:74],

            [_sw.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-14],
            [_sw.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],

            [_learnButton.trailingAnchor constraintEqualToAnchor:_sw.leadingAnchor constant:-10],
            [_learnButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_learnButton.widthAnchor constraintEqualToConstant:58],
            [_learnButton.heightAnchor constraintEqualToConstant:30],

            [_badge.trailingAnchor constraintLessThanOrEqualToAnchor:_learnButton.leadingAnchor constant:-8],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:52],
        ]];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return self;
}

@end

@interface ProbeViewController ()
@property (nonatomic, strong) NSArray<NSDictionary *> *keys;
/// 学习结果只放内存：App 被系统杀掉/重启后自动清空，绝不落盘
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSDictionary *> *learned;
@property (nonatomic, assign) NSInteger pendingIndex;   // 正在学习的编号，-1 表示没在学
@end

@implementation ProbeViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"学习按键";
    self.learned = [NSMutableDictionary dictionary];
    self.pendingIndex = -1;
    self.keys = [self buildKeyList];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;

    UIBarButtonItem *copy = [[UIBarButtonItem alloc] initWithTitle:@"复制日志"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(doCopy)];
    self.navigationItem.rightBarButtonItem = copy;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onBecomeActive)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - 列表构建（排除三个已固定键）

- (NSArray<NSDictionary *> *)buildKeyList {
    HapticPrefs *prefs = [HapticPrefs shared];

    NSMutableSet<NSString *> *fixed = [NSMutableSet set];
    for (NSInteger i = 0; i < HapticToggleCount; i++) {
        NSDictionary *m = [prefs fixedMappingForToggle:(HapticToggle)i];
        [fixed addObject:[NSString stringWithFormat:@"%@|%@", m[@"domain"], m[@"key"]]];
    }

    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithSet:fixed];

    NSArray *groups = @[[prefs probeCandidatesForToggle:HapticToggleRing],
                        [prefs probeCandidatesForToggle:HapticToggleSilent],
                        [prefs probeCandidatesForToggle:HapticToggleSystem]];
    NSUInteger maxCount = 0;
    for (NSArray *g in groups) maxCount = MAX(maxCount, g.count);

    for (NSUInteger i = 0; i < maxCount && out.count < kLearnKeyCount; i++) {
        for (NSArray *g in groups) {
            if (i >= g.count || out.count >= kLearnKeyCount) continue;
            NSDictionary *c = g[i];
            NSString *sid = [NSString stringWithFormat:@"%@|%@", c[@"domain"], c[@"key"]];
            if ([seen containsObject:sid]) continue;
            [seen addObject:sid];
            [out addObject:c];
        }
    }
    return out;
}

- (BOOL)isKeyFixed:(NSDictionary *)cand {
    HapticPrefs *prefs = [HapticPrefs shared];
    for (NSInteger i = 0; i < HapticToggleCount; i++) {
        NSDictionary *m = [prefs fixedMappingForToggle:(HapticToggle)i];
        if ([m[@"domain"] isEqual:cand[@"domain"]] && [m[@"key"] isEqual:cand[@"key"]]) return YES;
    }
    return NO;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.keys.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return nil; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return nil; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSNumber *idx = @(indexPath.row);
    NSDictionary *learnedKey = self.learned[idx];

    ProbeKeyCell *cell = [[ProbeKeyCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.badge.text = learnedKey ? [NSString stringWithFormat:@"按键%ld ✓", (long)(indexPath.row + 1)]
                                 : [NSString stringWithFormat:@"按键%ld", (long)(indexPath.row + 1)];

    cell.learnButton.tag = indexPath.row;
    [cell.learnButton addTarget:self action:@selector(onLearn:) forControlEvents:UIControlEventTouchUpInside];

    cell.sw.tag = indexPath.row;
    [cell.sw removeTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];
    [cell.sw addTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];

    // 没学习过的行：开关是空的、不可拨，绝不会写到系统里
    if (learnedKey) {
        cell.sw.enabled = YES;
        id v = [self readValueFor:learnedKey];
        BOOL on = [v isKindOfClass:[NSNumber class]] ? [v boolValue] : NO;
        [cell.sw setOn:on animated:NO];
    } else {
        cell.sw.enabled = NO;
        [cell.sw setOn:NO animated:NO];
    }
    return cell;
}

- (id)readValueFor:(NSDictionary *)cand {
    NSDictionary *info = [[HapticPrefs shared] infoForCandidate:cand];
    if ([info[@"exists"] boolValue] && [info[@"value"] isEqualToString:@"true"]) return @YES;
    return @NO;
}

#pragma mark - 学习流程（记快照 → 去设置拨一次 → 回来自动完成）

- (void)onLearn:(UIButton *)sender {
    NSInteger idx = sender.tag;

    // 已经在学这一行 → 再点一次＝取消
    if (self.pendingIndex == idx) {
        self.pendingIndex = -1;
        [[HapticPrefs shared] appendLog:[NSString stringWithFormat:@"学习 按键%ld 已取消", (long)(idx + 1)]];
        [self alert:[NSString stringWithFormat:@"已取消 按键%ld", (long)(idx + 1)] message:@"没有记录任何内容。"];
        return;
    }

    // 重新学＝先清掉这一行原来的结果
    [self.learned removeObjectForKey:@(idx)];
    [self.tableView reloadData];

    NSString *err = nil;
    if (![[HapticPrefs shared] takeBaselineSnapshot:&err]) {
        [self alert:@"无法开始学习" message:err ?: @"记快照失败"];
        return;
    }
    self.pendingIndex = idx;
    [[HapticPrefs shared] appendLog:[NSString stringWithFormat:@"学习 按键%ld 开始（已记快照）", (long)(idx + 1)]];

    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"正在学习 按键%ld", (long)(idx + 1)]
                         message:@"去「设置 → 声音与触感」，把你想学的那个开关拨一次（只拨一个），然后回到本 App，会自动完成学习。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"去设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self openSoundsSettings];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        self.pendingIndex = -1;
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)onBecomeActive {
    if (self.pendingIndex < 0) return;
    NSInteger idx = self.pendingIndex;
    self.pendingIndex = -1;
    HapticPrefs *prefs = [HapticPrefs shared];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<NSDictionary *> *diffs = [prefs analyzeDiff];
        [prefs saveDiffReport:diffs];

        NSDictionary *best = nil;
        NSInteger bestScore = -1;
        for (NSDictionary *d in diffs) {
            if ([self isKeyFixed:d]) continue;                       // 已固定的三个键一律跳过
            NSString *o = d[@"old"], *n = d[@"new"];
            BOOL boolish = ([o isEqualToString:@"true"] || [o isEqualToString:@"false"] || [o isEqualToString:@"0"] || [o isEqualToString:@"1"] || [o isEqualToString:@"—"]) &&
                           ([n isEqualToString:@"true"] || [n isEqualToString:@"false"] || [n isEqualToString:@"0"] || [n isEqualToString:@"1"]);
            if (!boolish) continue;
            NSString *l = [d[@"key"] lowercaseString];
            NSInteger score = 0;
            if ([l containsString:@"haptic"]) score += 3;
            if ([l containsString:@"vibrat"]) score += 3;
            if ([l containsString:@"taptic"]) score += 2;
            if ([l containsString:@"silent"]) score += 2;
            if ([l containsString:@"ring"]) score += 2;
            if ([l containsString:@"system"]) score += 2;
            if ([l containsString:@"controller"] || [l containsString:@"volume"]) score -= 3;
            if (score > bestScore) { bestScore = score; best = d; }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (!best) {
                [prefs appendLog:[NSString stringWithFormat:@"学习 按键%ld 无可用差异（%lu 条）",
                                  (long)(idx + 1), (unsigned long)diffs.count]];
                [self alert:@"没学到东西"
                     message:@"拨动期间没有抓到可用的布尔变化，或者变化的只有已固定的那三个键。\n\n换个开关再试一次（只拨一个，别同时拨两个）。"];
                [self.tableView reloadData];
                return;
            }
            NSDictionary *cand = @{@"domain": best[@"domain"], @"key": best[@"key"]};
            self.learned[@(idx)] = cand;
            [prefs appendLog:[NSString stringWithFormat:@"学习 按键%ld 完成 %@·%@ %@→%@",
                              (long)(idx + 1), best[@"domain"], best[@"key"], best[@"old"], best[@"new"]]];
            [self.tableView reloadData];
            [self alert:[NSString stringWithFormat:@"学习完成 按键%ld", (long)(idx + 1)]
                message:[NSString stringWithFormat:@"已绑定 %@ · %@\n\n现在这一行的开关可以拨了；主界面三个固定开关不受影响。\n注意：App 被杀掉或重启后，这里的学习结果会自动清空。",
                         best[@"domain"], best[@"key"]]];
        });
    });
}

#pragma mark - 拨开关（只有学习过的行才能拨）

- (void)onSwitch:(UISwitch *)sender {
    NSDictionary *cand = self.learned[@(sender.tag)];
    if (!cand) {   // 没学过：直接回弹，绝不写系统
        [sender setOn:NO animated:YES];
        return;
    }
    BOOL ok = [[HapticPrefs shared] writeSingleValue:sender.isOn domain:cand[@"domain"] key:cand[@"key"]];
    NSDictionary *after = [[HapticPrefs shared] infoForCandidate:cand];
    [[HapticPrefs shared] appendLog:[NSString stringWithFormat:@"按键%ld %@·%@ → %@ 结果=%@ 回读=%@",
        (long)(sender.tag + 1), cand[@"domain"], cand[@"key"], sender.isOn ? @"开" : @"关",
        ok ? @"OK" : @"FAIL", after[@"value"]]];
    if (!ok) {
        [sender setOn:!sender.isOn animated:YES];
        [self alert:@"写入失败" message:@"检查是否用 TrollStore 安装"];
    }
}

#pragma mark - 其他

- (void)openSoundsSettings {
    NSArray *urls = @[@"App-Prefs:root=Sounds", @"prefs:root=Sounds"];
    for (NSString *str in urls) {
        NSURL *url = [NSURL URLWithString:str];
        if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
            return;
        }
    }
}

- (void)doCopy {
    HapticPrefs *prefs = [HapticPrefs shared];
    NSInteger n = [prefs logLineCount];
    if (n == 0) {
        [self alert:@"日志是空的" message:@"先学一个按键再来。"];
        return;
    }
    UIPasteboard.generalPasteboard.string = [prefs sanitizedLogText];
    [prefs clearLog];
    [self alert:@"已复制并清空" message:[NSString stringWithFormat:@"%ld 行日志已复制（已脱敏），粘贴发我即可。", (long)n]];
}

- (void)alert:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end