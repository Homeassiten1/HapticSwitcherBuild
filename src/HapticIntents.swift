import AppIntents
import Foundation

// MARK: - 公共执行体

@available(iOS 16.0, *)
enum HapticRunner {
    static func apply(_ target: Int32, _ state: Int32) -> Bool {
        return HapticBridgeApply(target, state) != 0
    }
}

// MARK: - 响铃触感

@available(iOS 16.0, *)
struct RingHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "响铃触感 开"
    static var description = IntentDescription("打开「设置 → 声音与触感 → 响铃模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = HapticRunner.apply(0, 1)
        return .result(dialog: IntentDialog(stringLiteral: ok ? "响铃触感已打开" : "响铃触感写入失败"))
    }
}

@available(iOS 16.0, *)
struct RingHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "响铃触感 关"
    static var description = IntentDescription("关闭「设置 → 声音与触感 → 响铃模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = HapticRunner.apply(0, 0)
        return .result(dialog: IntentDialog(stringLiteral: ok ? "响铃触感已关闭" : "响铃触感写入失败"))
    }
}

// MARK: - 静音触感

@available(iOS 16.0, *)
struct SilentHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "静音触感 开"
    static var description = IntentDescription("打开「设置 → 声音与触感 → 静音模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = HapticRunner.apply(1, 1)
        return .result(dialog: IntentDialog(stringLiteral: ok ? "静音触感已打开" : "静音触感写入失败"))
    }
}

@available(iOS 16.0, *)
struct SilentHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "静音触感 关"
    static var description = IntentDescription("关闭「设置 → 声音与触感 → 静音模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = HapticRunner.apply(1, 0)
        return .result(dialog: IntentDialog(stringLiteral: ok ? "静音触感已关闭" : "静音触感写入失败"))
    }
}

// MARK: - 系统触感反馈

@available(iOS 16.0, *)
struct SystemHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "系统触感反馈 开"
    static var description = IntentDescription("打开「设置 → 声音与触感 → 系统触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = HapticRunner.apply(2, 1)
        return .result(dialog: IntentDialog(stringLiteral: ok ? "系统触感反馈已打开" : "系统触感反馈写入失败"))
    }
}

@available(iOS 16.0, *)
struct SystemHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "系统触感反馈 关"
    static var description = IntentDescription("关闭「设置 → 声音与触感 → 系统触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = HapticRunner.apply(2, 0)
        return .result(dialog: IntentDialog(stringLiteral: ok ? "系统触感反馈已关闭" : "系统触感反馈写入失败"))
    }
}

// MARK: - 三个一起

@available(iOS 16.0, *)
struct AllHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "全部触感 开"
    static var description = IntentDescription("三个触感开关一起打开")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var okCount = 0
        for i in 0..<3 where HapticRunner.apply(Int32(i), 1) { okCount += 1 }
        return .result(dialog: IntentDialog(stringLiteral: "已打开 \(okCount)/3 个触感开关"))
    }
}

@available(iOS 16.0, *)
struct AllHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "全部触感 关"
    static var description = IntentDescription("三个触感开关一起关闭")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var okCount = 0
        for i in 0..<3 where HapticRunner.apply(Int32(i), 0) { okCount += 1 }
        return .result(dialog: IntentDialog(stringLiteral: "已关闭 \(okCount)/3 个触感开关"))
    }
}

// MARK: - 让「快捷指令」直接列出来

@available(iOS 16.0, *)
struct HapticShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SystemHapticOnIntent(),
                    phrases: ["用 \(.applicationName) 打开系统触感反馈"],
                    shortTitle: "系统触感反馈 开",
                    systemImageName: "hand.tap")
        AppShortcut(intent: SystemHapticOffIntent(),
                    phrases: ["用 \(.applicationName) 关闭系统触感反馈"],
                    shortTitle: "系统触感反馈 关",
                    systemImageName: "hand.tap")
        AppShortcut(intent: SilentHapticOnIntent(),
                    phrases: ["用 \(.applicationName) 打开静音触感"],
                    shortTitle: "静音触感 开",
                    systemImageName: "bell.slash")
        AppShortcut(intent: SilentHapticOffIntent(),
                    phrases: ["用 \(.applicationName) 关闭静音触感"],
                    shortTitle: "静音触感 关",
                    systemImageName: "bell.slash")
        AppShortcut(intent: RingHapticOnIntent(),
                    phrases: ["用 \(.applicationName) 打开响铃触感"],
                    shortTitle: "响铃触感 开",
                    systemImageName: "bell")
        AppShortcut(intent: RingHapticOffIntent(),
                    phrases: ["用 \(.applicationName) 关闭响铃触感"],
                    shortTitle: "响铃触感 关",
                    systemImageName: "bell")
    }
}