import AppIntents
import Foundation

// MARK: - 参数枚举

@available(iOS 16.0, *)
enum HapticToggleTarget: String, AppEnum {
    case ring, silent, system

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "触感开关")
    static var caseDisplayRepresentations: [HapticToggleTarget: DisplayRepresentation] = [
        .ring: DisplayRepresentation(title: "响铃触感"),
        .silent: DisplayRepresentation(title: "静音触感"),
        .system: DisplayRepresentation(title: "系统触感"),
    ]
}

@available(iOS 16.0, *)
enum HapticSwitchState: String, AppEnum {
    case on, off, toggle

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "状态")
    static var caseDisplayRepresentations: [HapticSwitchState: DisplayRepresentation] = [
        .on: DisplayRepresentation(title: "开"),
        .off: DisplayRepresentation(title: "关"),
        .toggle: DisplayRepresentation(title: "切换"),
    ]
}

// MARK: - 意图

@available(iOS 16.0, *)
struct SetHapticIntent: AppIntent {
    static var title: LocalizedStringResource = "设置触感开关"
    static var description = IntentDescription("直接开关「设置 → 声音与触感」里的响铃 / 静音 / 系统触感")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "哪个开关")
    var target: HapticToggleTarget

    @Parameter(title: "设置为")
    var state: HapticSwitchState

    init() {}

    init(target: HapticToggleTarget, state: HapticSwitchState) {
        self.target = target
        self.state = state
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let idx: Int32 = target == .ring ? 0 : (target == .silent ? 1 : 2)
        let st: Int32 = state == .on ? 1 : (state == .off ? 0 : 2)
        let ok = HapticBridgeApply(idx, st) != 0
        let name = target == .ring ? "响铃触感" : (target == .silent ? "静音触感" : "系统触感")
        let action = state == .toggle ? "切换" : (state == .on ? "打开" : "关闭")
        let text = ok ? "\(name)已\(action)" : "\(name)写入失败，请检查 TrollStore 安装"
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

@available(iOS 16.0, *)
struct AllHapticIntent: AppIntent {
    static var title: LocalizedStringResource = "全部触感开关"
    static var description = IntentDescription("三个触感开关一起打开或关闭")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "设置为")
    var state: HapticSwitchState

    init() {}

    init(state: HapticSwitchState) {
        self.state = state
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let st: Int32 = state == .on ? 1 : (state == .off ? 0 : 2)
        var okCount = 0
        for i in 0..<3 {
            if HapticBridgeApply(Int32(i), st) != 0 {
                okCount += 1
            }
        }
        return .result(dialog: "已处理 \(okCount)/3 个触感开关")
    }
}

// MARK: - 让快捷指令/Spotlight 直接列出来

@available(iOS 16.0, *)
struct HapticShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetHapticIntent(),
                    phrases: ["用 \(.applicationName) 设置触感"],
                    shortTitle: "设置触感",
                    systemImageName: "hand.tap")
        AppShortcut(intent: AllHapticIntent(state: .off),
                    phrases: ["用 \(.applicationName) 全部关闭触感"],
                    shortTitle: "触感全关",
                    systemImageName: "hand.tap.fill")
    }
}