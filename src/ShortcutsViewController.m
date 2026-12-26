#import "ShortcutsViewController.h"
#import "HapticPrefs.h"

@interface ShortcutsViewController ()
@property (nonatomic, strong) NSArray<NSString *> *items;
@end

@implementation ShortcutsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"快捷指令";
    self.items = @[
        @"静音模式 开",
        @"静音模式 关",
        @"响铃模式 触感反馈 开",
        @"响铃模式 触感反馈 关",
        @"静音模式 触感反馈 开",
        @"静音模式 触感反馈 关",
        @"系统 触感反馈 开",
        @"系统 触感反馈 关",
        @"触感自检",
    ];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @"「快捷指令」App 里可直接添加的动作";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"「快捷指令」→ 新建 → 搜索「触感开关」→ 选上面任意一条。动作在后台执行，不会跳回本 App。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.text = self.items[indexPath.row];
    cell.textLabel.textColor = UIColor.labelColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

@end