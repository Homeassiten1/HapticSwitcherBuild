#import "PrefsToolViewController.h"
#import "HapticPrefs.h"

@interface ProbeCell : UITableViewCell
@property (nonatomic, copy) void (^onToggle)(BOOL value);
@end

@implementation ProbeCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseIdentifier]) {
        UISwitch *sw = [[UISwitch alloc] init];
        [sw addTarget:self action:@selector(swChanged:) forControlEvents:UIControlEventValueChanged];
        self.accessoryView = sw;
        self.textLabel.numberOfLines = 0;
        self.detailTextLabel.numberOfLines = 0;
        self.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    }
    return self;
}
- (UISwitch *)toggle { return (UISwitch *)self.accessoryView; }
- (void)swChanged:(UISwitch *)sw { if (self.onToggle) self.onToggle(sw.isOn); }
@end

@interface PrefsToolViewController ()
@property (nonatomic, strong) NSArray<NSDictionary *> *diffs;
@property (nonatomic, strong) NSArray<NSDictionary *> *candidates;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation PrefsToolViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"键名校准";
    self.diffs = @[];
    self.candidates = @[];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:self.spinner];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refreshTables)
                                                 name:kHapticDidChangeNotification
                                               object:nil];

    [self scanKeys];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refreshTables {
    [self.tableView reloadData];
}

- (void)runInBackground:(void (^)(void))work {
    self.spinner.hidden = NO;
    [self.spinner startAnimating];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        work();
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.spinner stopAnimating];
            [self.tableView reloadData];
        });
    });
}

- (NSArray<NSString *> *)toggleNames {
    return @[@"响铃模式触感", @"静音模式触感", @"系统触感反馈"];
}

- (NSInteger)candidateCountForSection:(NSInteger)section {
    return (NSInteger)[[HapticPrefs shared] builtinCandidatesForToggle:(HapticToggle)(section - 2)].count;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 7; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 3;
        case 1: return MAX((NSInteger)self.diffs.count, 1);
        case 2:
        case 3:
        case 4: return [self candidateCountForSection:section];
        case 5: return MAX((NSInteger)self.candidates.count, 1);
        case 6: return 4;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"A · 一键学习（最稳）";
    if (section == 1) return @"差异结果（点一条指定用途）";
    if (section >= 2 && section <= 4) {
        HapticToggle t = (HapticToggle)(section - 2);
        NSDictionary *learned = [[HapticPrefs shared] learnedMappingForToggle:t];
        NSString *suffix = learned ? @"✅ 已确定" : @"· 待确定";
        return [NSString stringWithFormat:@"B · %@ %@", [self toggleNames][t], suffix];
    }
    if (section == 5) return @"本机相关键（点一条指定用途）";
    if (section == 6) return @"当前映射";
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    HapticPrefs *prefs = [HapticPrefs shared];
    if (section == 0) {
        NSDate *d = [prefs baselineDate];
        NSString *when = d ? [NSDateFormatter localizedStringFromDate:d dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterMediumStyle] : @"尚未记录";
        return [NSString stringWithFormat:@"① 记录快照 → ② 打开设置，只拨「一个」开关（比如响铃触感）→ ③ 回来点分析 → ④ 点差异条目指定用途。一次只拨一个，结果最干净。\n\n快照时间：%@", when];
    }
    if (section == 1) return @"只列出期间发生变化的标量偏好键。若一条都没有，说明该开关不落盘到偏好文件，请用下面的「逐个试探」。";
    if (section >= 2 && section <= 4) {
        if (section == 3) return @"静音这一项已在你的 iOS 16.2 上验证可用（VibrateOnSilent），可不动。";
        return @"用法：拨这里的某一个键 → 立刻去「设置 → 声音与触感」看这个开关有没有跟着动。动了就点这一行，指定给这个开关。标注「存在」的键是本机真实存在的，优先试这些。";
    }
    if (section == 5) return @"扫描所有偏好域里键名带 haptic / vibrat / taptic / silent / ring 的条目，可指定用途。";
    if (section == 6) return @"已校准的键会优先使用；未校准的开关按候选键逐个写。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    HapticPrefs *prefs = [HapticPrefs shared];

    if (indexPath.section == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.numberOfLines = 0;
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"① 开始学习（记快照 + 跳设置）";
            cell.detailTextLabel.text = @"点它会自动跳设置，拨完开关切回来自动出结果";
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"② 打开 设置 → 声音与触感";
            cell.detailTextLabel.text = @"手动拨一个开关，再回来分析";
        } else {
            cell.textLabel.text = @"③ 分析差异";
            cell.detailTextLabel.text = [prefs baselineDate] ? @"对比快照，列出期间变化的键" : @"先记录快照";
        }
        cell.textLabel.textColor = UIColor.systemBlueColor;
        return cell;
    }

    if (indexPath.section == 1) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.numberOfLines = 0;
        cell.detailTextLabel.numberOfLines = 0;
        if (self.diffs.count == 0) {
            cell.textLabel.text = @"暂无差异";
            cell.detailTextLabel.text = @"先记录快照，去设置拨一个开关，然后分析";
            cell.textLabel.textColor = UIColor.secondaryLabelColor;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        NSDictionary *d = self.diffs[indexPath.row];
        NSInteger sug = [HapticPrefs suggestedToggleForKey:d[@"key"]];
        NSString *tag = sug == HapticToggleRing ? @"★响铃 " : (sug == HapticToggleSilent ? @"★静音 " : (sug == HapticToggleSystem ? @"★系统 " : @""));
        cell.textLabel.text = [NSString stringWithFormat:@"%@%@", tag, d[@"key"]];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  %@ → %@", d[@"domain"], d[@"old"], d[@"new"]];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (indexPath.section >= 2 && indexPath.section <= 4) {
        HapticToggle t = (HapticToggle)(indexPath.section - 2);
        NSArray *cands = [prefs builtinCandidatesForToggle:t];
        NSDictionary *cand = cands[indexPath.row];
        NSDictionary *info = [prefs infoForCandidate:cand];
        NSDictionary *learned = [prefs learnedMappingForToggle:t];

        ProbeCell *cell = [[ProbeCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.text = cand[@"key"];
        NSString *state = [info[@"exists"] boolValue] ? [NSString stringWithFormat:@"存在 · %@", info[@"value"]] : @"缺失";
        BOOL isCurrent = learned && [learned[@"key"] isEqual:cand[@"key"]] && [learned[@"domain"] isEqual:cand[@"domain"]];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@%@", cand[@"domain"], state, isCurrent ? @" · 当前使用" : @""];
        UISwitch *sw = [cell toggle];
        sw.on = [info[@"exists"] boolValue] ? [info[@"value"] isEqualToString:@"true"] : NO;
        sw.onTintColor = isCurrent ? UIColor.systemGreenColor : nil;
        __weak typeof(self) weakSelf = self;
        cell.onToggle = ^(BOOL value) {
            BOOL ok = [prefs writeSingleValue:value domain:cand[@"domain"] key:cand[@"key"]];
            NSString *msg = ok
                ? [NSString stringWithFormat:@"已写入 %@.%@ = %@\n\n现在去「设置 → 声音与触感」看「%@」有没有跟着变。变了就点这一行指定给它。", cand[@"domain"], cand[@"key"], value ? @"开" : @"关", weakSelf.toggleNames[t]]
                : @"写入失败：检查是否用 TrollStore 安装（需要 no-sandbox 权限）";
            [weakSelf showAlert:ok ? @"已发送" : @"写入失败" message:msg];
        };
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    if (indexPath.section == 5) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.numberOfLines = 0;
        cell.detailTextLabel.numberOfLines = 0;
        if (self.candidates.count == 0) {
            cell.textLabel.text = @"未扫描到相关键";
            cell.detailTextLabel.text = @"可能本机键名不含这些关键字";
            cell.textLabel.textColor = UIColor.secondaryLabelColor;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        NSDictionary *c = self.candidates[indexPath.row];
        cell.textLabel.text = c[@"key"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ = %@", c[@"domain"], c[@"value"]];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (indexPath.row < HapticToggleCount) {
        cell.textLabel.text = [self toggleNames][indexPath.row];
        cell.detailTextLabel.text = [prefs mappingTextForToggle:(HapticToggle)indexPath.row];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = @"清除所有校准映射";
        cell.textLabel.textColor = UIColor.systemRedColor;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    HapticPrefs *prefs = [HapticPrefs shared];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            [prefs beginLearningSession];
            [self showAlert:@"已记下当前状态" message:@"马上跳到「设置 → 声音与触感」。\n\n把要定位的开关拨一次，然后切回本 App，会自动对比并列出变化的键。"];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self openSoundsSettings];
            });
        } else if (indexPath.row == 1) {
            [self openSoundsSettings];
        } else {
            if (![prefs baselineDate]) {
                [self showAlert:@"还没记录快照" message:@"先点①记录快照。"];
                return;
            }
            [self runInBackground:^{
                self.diffs = [prefs analyzeDiff];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showAlert:(self.diffs.count ? @"发现差异" : @"没有发现差异")
                             message:self.diffs.count
                                 ? [NSString stringWithFormat:@"共 %lu 条变化，点差异条目把它指定给刚刚拨的那个开关。", (unsigned long)self.diffs.count]
                                 : @"拨动期间没有偏好值变化：这个开关可能不落盘到偏好文件，改用下面的「逐个试探」。"];
                });
            }];
        }
        return;
    }

    if (indexPath.section == 1 && self.diffs.count) {
        NSDictionary *d = self.diffs[indexPath.row];
        [self askAssignDomain:d[@"domain"] key:d[@"key"] detail:[NSString stringWithFormat:@"%@ → %@", d[@"old"], d[@"new"]]];
        return;
    }

    if (indexPath.section >= 2 && indexPath.section <= 4) {
        HapticToggle t = (HapticToggle)(indexPath.section - 2);
        NSDictionary *cand = [prefs builtinCandidatesForToggle:t][indexPath.row];
        [self askAssignDomain:cand[@"domain"] key:cand[@"key"] detail:@"取自试探列表"];
        return;
    }

    if (indexPath.section == 5 && self.candidates.count) {
        NSDictionary *c = self.candidates[indexPath.row];
        [self askAssignDomain:c[@"domain"] key:c[@"key"] detail:[NSString stringWithFormat:@"当前值 %@", c[@"value"]]];
        return;
    }

    if (indexPath.section == 6) {
        if (indexPath.row < HapticToggleCount) {
            NSDictionary *m = [prefs learnedMappingForToggle:(HapticToggle)indexPath.row];
            if (m) {
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"解除这条映射？"
                                                                            message:[NSString stringWithFormat:@"%@ · %@", m[@"domain"], m[@"key"]]
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [ac addAction:[UIAlertAction actionWithTitle:@"解除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
                    [prefs setLearnedMapping:nil forToggle:(HapticToggle)indexPath.row];
                }]];
                [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [self presentViewController:ac animated:YES completion:nil];
            }
        } else {
            [prefs clearAllMappings];
            [self.tableView reloadData];
        }
        return;
    }
}

#pragma mark - 指定用途

- (void)askAssignDomain:(NSString *)domain key:(NSString *)key detail:(NSString *)detail {
    NSString *title = [NSString stringWithFormat:@"%@ · %@\n%@", domain, key, detail];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:@"把它指定给哪个开关？"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names = [self toggleNames];
    for (NSInteger i = 0; i < HapticToggleCount; i++) {
        [ac addAction:[UIAlertAction actionWithTitle:names[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [[HapticPrefs shared] setLearnedMapping:@{@"domain": domain, @"key": key} forToggle:(HapticToggle)i];
            [self.tableView reloadData];
            [self showAlert:@"已保存映射" message:[NSString stringWithFormat:@"%@ · %@ → %@", domain, key, names[i]]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = self.view;
        ac.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    }
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - 其它

- (void)scanKeys {
    [self runInBackground:^{
        self.candidates = [[HapticPrefs shared] scanCandidateKeys];
    }];
}

- (void)openSoundsSettings {
    NSArray *urls = @[@"App-Prefs:root=Sounds", @"prefs:root=Sounds", @"App-prefs:root=Sounds"];
    for (NSString *s in urls) {
        NSURL *url = [NSURL URLWithString:s];
        if (!url) continue;
        if ([[UIApplication sharedApplication] canOpenURL:url]) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
            return;
        }
    }
    [self showAlert:@"跳转被系统拦住了" message:@"请手动打开「设置 → 声音与触感」。"];
}

- (void)showAlert:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end