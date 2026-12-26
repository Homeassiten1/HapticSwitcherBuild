#import "MainViewController.h"
#import "HapticPrefs.h"
#import "SilentMode.h"
#import "ProbeViewController.h"
#import "LogViewController.h"
#import "ShortcutsViewController.h"

static const NSInteger kSilentSwitchTag = 100;

@interface MainViewController ()
@property (nonatomic, copy) NSArray<NSString *> *ringTitles;
@property (nonatomic, assign) int silentState;        // 1 静音 / 0 响铃 / -1 读不到 / -2 未检测
@property (nonatomic, copy) NSString *silentDetail;   // 取不到时的原因
@property (nonatomic, assign) BOOL silentBusy;        // 后台正在读写（主线程绝不等）
@end

@implementation MainViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.ringTitles = @[
        @"响铃模式下提供触感反馈",
        @"静音模式下提供触感反馈",
        @"系统触感反馈",
    ];
    self.title = @"触感开关";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 50;
    self.silentState = -2;   // 启动不做任何静音探测，避免 XPC 卡住主线程

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refreshAll)
                                                 name:kHapticDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refreshAll)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 注意：主线程绝对不能碰 AVSystemController（XPC 转发型对象，等 mediaserverd 会卡成「开屏都看不到」）。
    // v4.4：只在后台线程读一次铃声音量，读到再回主线程刷界面；读失败就保持"未检测"。
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        MainViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *d = nil;
        int v = HMSilentGet(&d);
        if (v < 0) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            MainViewController *me = weakSelf;
            if (!me || me.silentBusy) return;
            me.silentState = v;
            [me.tableView reloadData];
        });
    });
}

- (void)refreshAll {
    [self.tableView reloadData];
}

#pragma mark - Table 结构

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 3;   // 响铃 / 静音 / 系统 触感
        case 1: return 1;   // 静音模式
        case 2: return 2;   // 学习按键 / 快捷指令
        case 3: return 1;   // 关于
        case 4: return 1;   // 调试：复制日志（后期移除）
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"触感反馈";
        case 1: return @"静音 / 响铃";
        case 3: return @"关于";
        case 4: return @"调试";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return nil;
}

#pragma mark - Cell

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    HapticPrefs *prefs = [HapticPrefs shared];

    // 三个触感开关
    if (indexPath.section == 0) {
        HapticToggle toggle = (HapticToggle)indexPath.row;
        UITableViewCell *sc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        sc.textLabel.text = self.ringTitles[toggle];
        sc.textLabel.numberOfLines = 0;
        sc.textLabel.textColor = UIColor.labelColor;
        sc.detailTextLabel.text = [prefs fixedMappingForToggle:toggle][@"key"];
        sc.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        sc.selectionStyle = UITableViewCellSelectionStyleNone;

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
        sw.tag = toggle;
        sw.on = [prefs readBoolForToggle:toggle];
        [sw addTarget:self action:@selector(onSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        sc.accessoryView = sw;
        return sc;
    }

    // 静音 / 响铃
    if (indexPath.section == 1) {
        UITableViewCell *sc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        sc.textLabel.text = @"静音模式";
        sc.textLabel.textColor = UIColor.labelColor;
        if (self.silentBusy) {
            sc.detailTextLabel.text = @"正在读写（后台跑，界面不等）";
        } else if (self.silentState == 1) {
            sc.detailTextLabel.text = @"当前：静音";
        } else if (self.silentState == 0) {
            sc.detailTextLabel.text = @"当前：响铃";
        } else if (self.silentState == -2) {
            sc.detailTextLabel.text = @"未检测（点开关才会去读）";
        } else {
            sc.detailTextLabel.text = [NSString stringWithFormat:@"读不到（%@）", self.silentDetail ?: @"-"];
        }
        sc.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        sc.selectionStyle = UITableViewCellSelectionStyleNone;

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
        sw.tag = kSilentSwitchTag;
        sw.on = (self.silentState == 1);
        sw.enabled = !self.silentBusy;
        [sw addTarget:self action:@selector(onSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        sc.accessoryView = sw;
        return sc;
    }

    if (indexPath.section == 2) {
        UITableViewCell *sc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        if (indexPath.row == 0) {
            sc.textLabel.text = @"学习按键";
            sc.textLabel.textColor = UIColor.systemBlueColor;
            sc.detailTextLabel.text = @"点「学习」→ 去设置拨一次 → 回来自动完成";
        } else {
            sc.textLabel.text = @"快捷指令";
            sc.textLabel.textColor = UIColor.systemPurpleColor;
            sc.detailTextLabel.text = @"四个开关可在「快捷指令」里单独控制";
        }
        sc.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return sc;
    }

    if (indexPath.section == 4) {
        UITableViewCell *dc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        dc.textLabel.text = @"复制日志";
        dc.textLabel.textColor = UIColor.systemRedColor;
        dc.detailTextLabel.text = @"已脱敏 · 复制后清空";
        dc.accessoryType = UITableViewCellAccessoryNone;
        return dc;
    }

    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    if (indexPath.section == 3) {
        cell.textLabel.text = @"版本";
        NSString *v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
        cell.detailTextLabel.text = v;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

#pragma mark - 交互

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == 2) {
        UIViewController *vc = (indexPath.row == 0) ? (UIViewController *)[[ProbeViewController alloc] init]
                                                    : (UIViewController *)[[ShortcutsViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if (indexPath.section == 4) {
        [self copySanitizedLog];
        return;
    }
}

- (void)onSwitchChanged:(UISwitch *)sender {
    HapticPrefs *prefs = [HapticPrefs shared];

    if (sender.tag == kSilentSwitchTag) {
        if (self.silentBusy) return;
        [self beginSilentSet:sender.isOn];
        return;
    }

    HapticToggle toggle = (HapticToggle)sender.tag;
    BOOL want = sender.isOn;
    NSString *res = [prefs writeBoolDetailed:want forToggle:toggle];
    BOOL ok = [res hasPrefix:@"OK"];
    NSDictionary *m = [prefs fixedMappingForToggle:toggle];
    [prefs appendLog:[NSString stringWithFormat:@"开关 %@(%@) → %@ 结果=%@",
                      @[@"响铃", @"静音", @"系统"][toggle], m[@"key"], want ? @"开" : @"关", res]];
    if (!ok) {
        sender.on = !want;
        [self showAlert:@"写入失败" message:res];
    }
    [self.tableView reloadData];
}

- (void)beginSilentSet:(BOOL)want {
    self.silentBusy = YES;
    [self.tableView reloadData];

    HapticPrefs *prefs = [HapticPrefs shared];
    [prefs appendLog:[NSString stringWithFormat:@"静音 请求 → %@（后台执行）", want ? @"静音" : @"响铃"]];
    [prefs appendLog:[NSString stringWithFormat:@"静音 体检(无XPC) %@", HMSilentQuickReport()]];

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [prefs appendLog:[NSString stringWithFormat:@"静音 探针 %@", HMSilentProbe()]];
        [prefs appendLog:@"静音 开始写入"];
        NSString *detail = nil;
        int r = HMSilentSet(want ? 1 : 0, &detail);
        int now = HMSilentGet(NULL);
        if (r != 0) {
            [prefs appendLog:[NSString stringWithFormat:@"静音 diag %@", HMSilentDiagnostics()]];
        }
        [prefs appendLog:[NSString stringWithFormat:@"静音 结果 ret=%d read=%d (%@)", r, now, detail ?: @"-"]];

        dispatch_async(dispatch_get_main_queue(), ^{
            MainViewController *me = weakSelf;
            if (!me) return;
            me.silentBusy = NO;
            me.silentState = now;
            me.silentDetail = detail;
            [me.tableView reloadData];
            if (r != 0) {
                [me showAlert:@"静音设置失败" message:[NSString stringWithFormat:@"ret=%d\n%@", r, detail ?: @"-"]];
            }
        });
    });

    // 看门狗：12 秒还没回来，就先把界面放开，别让它看起来像卡死
    // （v4.7 多了属性通道 6 个 key 的逐个探测，整体耗时变长）
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        MainViewController *me = weakSelf;
        if (!me || !me.silentBusy) return;
        me.silentBusy = NO;
        me.silentDetail = @"超时：后台仍在等 mediaserverd";
        [me.tableView reloadData];
    });
}

- (void)copySanitizedLog {
    HapticPrefs *prefs = [HapticPrefs shared];
    NSInteger n = [prefs logLineCount];
    if (n == 0) {
        [self showAlert:@"日志是空的" message:@"现在没有可复制的内容。拨几下开关再去试。"];
        return;
    }
    NSString *text = [prefs sanitizedLogText];
    UIPasteboard.generalPasteboard.string = text;
    [prefs clearLog];
    [self.tableView reloadData];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已复制并清空"
                                                                message:[NSString stringWithFormat:@"%ld 行日志已复制到剪贴板，日志已清空。", (long)n]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showAlert:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end