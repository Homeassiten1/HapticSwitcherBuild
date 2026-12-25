#import "MainViewController.h"
#import "HapticPrefs.h"
#import "ProbeViewController.h"
#import "LogViewController.h"
#import "ShortcutsViewController.h"

@interface MainViewController ()
@property (nonatomic, copy) NSArray<NSString *> *ringTitles;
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

- (void)refreshAll {
    [self.tableView reloadData];
}

#pragma mark - Table 结构

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 2;   // 响铃 / 静音
        case 1: return 1;   // 系统触感
        case 2: return 2;   // 学习按键 / 快捷指令
        case 3: return 2;   // 日志
        case 4: return 1;   // 关于（只有版本）
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"响铃 / 静音模式切换";
        case 3: return @"日志";
        case 4: return @"关于";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return nil;
}

#pragma mark - Cell

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    HapticPrefs *prefs = [HapticPrefs shared];

    // 三个固定开关
    if (indexPath.section == 0 || indexPath.section == 1) {
        HapticToggle toggle = (indexPath.section == 1) ? HapticToggleSystem : (HapticToggle)indexPath.row;
        UITableViewCell *sc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        sc.textLabel.text = self.ringTitles[toggle];
        sc.textLabel.numberOfLines = 0;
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

    if (indexPath.section == 2) {
        UITableViewCell *sc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        if (indexPath.row == 0) {
            sc.textLabel.text = @"学习按键";
            sc.textLabel.textColor = UIColor.systemBlueColor;
            sc.detailTextLabel.text = @"点「学习」→ 去设置拨一次 → 回来自动完成";
        } else {
            sc.textLabel.text = @"快捷指令";
            sc.textLabel.textColor = UIColor.systemPurpleColor;
            sc.detailTextLabel.text = @"复制链接，用「打开 URL」控制开关";
        }
        sc.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return sc;
    }

    if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"复制日志（已脱敏）";
            cell.textLabel.textColor = UIColor.systemBlueColor;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 行 · 复制后自动清空", (long)[prefs logLineCount]];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.textLabel.text = @"日志（复制给我）";
            cell.textLabel.textColor = UIColor.systemGreenColor;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        return cell;
    }

    if (indexPath.section == 4) {
        cell.textLabel.text = @"版本";
        NSString *v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
        cell.detailTextLabel.text = v;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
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

    if (indexPath.section == 3 && indexPath.row == 0) {
        [self copySanitizedLog];
        return;
    }

    if (indexPath.section == 3 && indexPath.row == 1) {
        LogViewController *vc = [[LogViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

}

- (void)onSwitchChanged:(UISwitch *)sender {
    HapticToggle toggle = (HapticToggle)sender.tag;
    BOOL want = sender.isOn;
    NSString *err = nil;
    HapticPrefs *prefs = [HapticPrefs shared];
    BOOL ok = [prefs writeBool:want forToggle:toggle error:&err];
    NSDictionary *m = [prefs fixedMappingForToggle:toggle];
    [prefs appendLog:[NSString stringWithFormat:@"开关 %@(%@) → %@ 结果=%@",
                      @[@"响铃", @"静音", @"系统"][toggle], m[@"key"], want ? @"开" : @"关", ok ? @"OK" : @"FAIL"]];
    if (!ok) {
        sender.on = !want;
        [self showAlert:@"写入失败" message:err ?: @"未知错误"];
    }
    [self.tableView reloadData];
}

- (void)copySanitizedLog {
    HapticPrefs *prefs = [HapticPrefs shared];
    NSInteger n = [prefs logLineCount];
    if (n == 0) {
        [self showAlert:@"日志是空的" message:@"现在没有可复制的内容。拨几下开关或去「学习按键」试几个键再来。"];
        return;
    }
    NSString *text = [prefs sanitizedLogText];
    UIPasteboard.generalPasteboard.string = text;
    [prefs clearLog];
    [self.tableView reloadData];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已复制并清空"
                                                                message:[NSString stringWithFormat:@"%ld 行日志已复制到剪贴板（邮箱/UUID/长串数字/IP/手机号已打码），日志已清空，直接粘贴发我即可。", (long)n]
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