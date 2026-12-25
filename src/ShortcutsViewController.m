#import "ShortcutsViewController.h"
#import "HapticPrefs.h"

@interface ShortcutsViewController ()
@property (nonatomic, strong) NSArray<NSArray<NSString *> *> *items;   // @[标题, URL]
@end

@implementation ShortcutsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"快捷指令";
    self.items = @[
        @[@"全部打开", @"hapticsw://all/on"],
        @[@"全部关闭", @"hapticsw://all/off"],
        @[@"响铃触感 开", @"hapticsw://ring/on"],
        @[@"响铃触感 关", @"hapticsw://ring/off"],
        @[@"静音触感 开", @"hapticsw://silent/on"],
        @[@"静音触感 关", @"hapticsw://silent/off"],
        @[@"系统触感 开", @"hapticsw://system/on"],
        @[@"系统触感 关", @"hapticsw://system/off"],
        @[@"响铃触感 翻转", @"hapticsw://ring/toggle"],
        @[@"静音触感 翻转", @"hapticsw://silent/toggle"],
        @[@"系统触感 翻转", @"hapticsw://system/toggle"],
    ];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @"点一行＝复制该条链接";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"在「快捷指令」里新建快捷指令 → 添加操作「打开 URL」→ 粘贴这里的链接即可控制对应开关。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = self.items[indexPath.row][0];
    cell.textLabel.textColor = UIColor.systemBlueColor;
    cell.detailTextLabel.text = self.items[indexPath.row][1];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *url = self.items[indexPath.row][1];
    UIPasteboard.generalPasteboard.string = url;

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已复制"
                                                               message:[NSString stringWithFormat:@"%@\n\n去「快捷指令」→ 新建 → 加「打开 URL」→ 粘贴。", url]
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end