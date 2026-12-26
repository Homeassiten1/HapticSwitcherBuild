#import "MainViewController.h"
#import "HapticPrefs.h"
#import "SilentMode.h"
#import "ProbeViewController.h"
#import "LogViewController.h"
#import "ShortcutsViewController.h"

static const NSInteger kSilentSwitchTag = 100;

@interface MainViewController ()
@property (nonatomic, copy) NSArray<NSString *> *ringTitles;
@property (nonatomic, assign) int silentState;        // 1 静音 / 0 响铃 / -1 读不到
@property (nonatomic, copy) NSString *silentDetail;   // 取不到时的原因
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
    self.silentState = -1;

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
    [self refreshSilentState];
}

- (void)refreshSilentState {
    NSString *d = nil;
    self.silentState = HMSilentGet(&d);
    self.silentDetail = d;

    static BOOL loggedDiag = NO;
    HapticPrefs *p = [HapticPrefs shared];
    [p appendLog:[NSString stringWithFormat:@"silent 刷新=%d (%@)", self.silentState, d ?: @"-"]];
    if (self.silentState < 0 && !loggedDiag) {
        loggedDiag = YES;
        [p appendLog:[NSString stringWithFormat:@"silent diag %@", HMSilentDiagnostics()]];
    }
}

- (void)refreshAll {
    [self refreshSilentState];
    [self.tableView reloadData];
}

#pragma mark - Table 结构

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 4;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 3;   // 响铃 / 静音 / 系统 触感
        case 1: return 1;   // 静音模式
        case 2: return 2;   // 学习按键 / 快捷指令
        case 3: return 1;   // 关于
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"触感反馈";
        case 1: return @"静音 / 响铃";
        case 3: return @"关于";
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
        if (self.silentState == 1) {
            sc.detailTextLabel.text = @"当前：静音";
        } else if (self.silentState == 0) {
            sc.detailTextLabel.text = @"当前：响铃";
        } else {
            sc.detailTextLabel.text = [NSString stringWithFormat:@"读不到（%@）", self.silentDetail ?: @"-"];
        }
        sc.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        sc.selectionStyle = UITableViewCellSelectionStyleNone;

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
        sw.tag = kSilentSwitchTag;
        sw.on = (self.silentState == 1);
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
}

- (void)onSwitchChanged:(UISwitch *)sender {
    HapticPrefs *prefs = [HapticPrefs shared];

    if (sender.tag == kSilentSwitchTag) {
        int want = sender.isOn ? 1 : 0;
        NSString *detail = nil;
        int r = HMSilentSet(want, &detail);
        int now = HMSilentGet(NULL);
        self.silentState = now;
        self.silentDetail = detail;

        [prefs appendLog:[NSString stringWithFormat:@"开关 静音 → %@ ret=%d read=%d (%@)",
                          want ? @"静音" : @"响铃", r, now, detail ?: @"-"]];
        sender.on = (now == 1);
        [self.tableView reloadData];

        if (r != 0) {
            [self showAlert:@"静音设置失败" message:[NSString stringWithFormat:@"ret=%d\n%@", r, detail ?: @"-"]];
        }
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