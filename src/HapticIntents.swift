import AppIntents
import Foundation

// MARK: - 公共执行体
// 注意：perform() 不要碰任何 @MainActor 状态，否则系统会为了满足隔离把 App 拉到前台，
// 后台运行就会失败。

@available(iOS 16.0, *)
enum HapticRunner {
    /// 返回 (是否成功, 诊断码)，诊断码：OK-cf / OK-file / FAIL-perm / FAIL-file / FAIL-readback
    static func apply(_ target: Int32, _ state: Int32) -> (Bool, String) {
        var buf = [CChar](repeating: 0, count: 64)
        let ok = HapticBridgeApplyEx(target, state, &buf, 64)
        let code = String(cString: buf)
        return (ok != 0, code.isEmpty ? "FAIL-unknown" : code)
    }

    static func log(_ msg: String) {
        msg.withCString { HapticBridgeLog($0) }
    }
}

// MARK: - 响铃触感

@available(iOS 16.0, *)
struct RingHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "响铃触感 开"
    static var description = IntentDescription("打开「设置 → 声音与触感 → 响铃模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 响铃 开 开始")
        let (ok, code) = HapticRunner.apply(0, 1)
        let text = "响铃触感 开 · \(code)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: ok ? "响铃触感已打开（\(code)）" : "响铃触感失败：\(code)"))
    }
}

@available(iOS 16.0, *)
struct RingHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "响铃触感 关"
    static var description = IntentDescription("关闭「设置 → 声音与触感 → 响铃模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 响铃 关 开始")
        let (ok, code) = HapticRunner.apply(0, 0)
        let text = "响铃触感 关 · \(code)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: ok ? "响铃触感已关闭（\(code)）" : "响铃触感失败：\(code)"))
    }
}

// MARK: - 静音触感

@available(iOS 16.0, *)
struct SilentHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "静音触感 开"
    static var description = IntentDescription("打开「设置 → 声音与触感 → 静音模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 静音 开 开始")
        let (ok, code) = HapticRunner.apply(1, 1)
        let text = "静音触感 开 · \(code)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: ok ? "静音触感已打开（\(code)）" : "静音触感失败：\(code)"))
    }
}

@available(iOS 16.0, *)
struct SilentHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "静音触感 关"
    static var description = IntentDescription("关闭「设置 → 声音与触感 → 静音模式下提供触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 静音 关 开始")
        let (ok, code) = HapticRunner.apply(1, 0)
        let text = "静音触感 关 · \(code)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: ok ? "静音触感已关闭（\(code)）" : "静音触感失败：\(code)"))
    }
}

// MARK: - 系统触感反馈

@available(iOS 16.0, *)
struct SystemHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "系统触感反馈 开"
    static var description = IntentDescription("打开「设置 → 声音与触感 → 系统触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 系统 开 开始")
        let (ok, code) = HapticRunner.apply(2, 1)
        let text = "系统触感反馈 开 · \(code)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: ok ? "系统触感反馈已打开（\(code)）" : "系统触感反馈失败：\(code)"))
    }
}

@available(iOS 16.0, *)
struct SystemHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "系统触感反馈 关"
    static var description = IntentDescription("关闭「设置 → 声音与触感 → 系统触感反馈」")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 系统 关 开始")
        let (ok, code) = HapticRunner.apply(2, 0)
        let text = "系统触感反馈 关 · \(code)"
        return .result(value: text, dialog: IntentDialog(stringLiteral: ok ? "系统触感反馈已关闭（\(code)）" : "系统触感反馈失败：\(code)"))
    }
}

// MARK: - 三个一起

@available(iOS 16.0, *)
struct AllHapticOnIntent: AppIntent {
    static var title: LocalizedStringResource = "全部触感 开"
    static var description = IntentDescription("三个触感开关一起打开")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 全部 开 开始")
        var okCount = 0
        var codes: [String] = []
        for i in 0..<3 {
            let (ok, code) = HapticRunner.apply(Int32(i), 1)
            if ok { okCount += 1 }
            codes.append(code)
        }
        let text = "全部触感 开 \(okCount)/3 · \(codes.joined(separator: ","))"
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

@available(iOS 16.0, *)
struct AllHapticOffIntent: AppIntent {
    static var title: LocalizedStringResource = "全部触感 关"
    static var description = IntentDescription("三个触感开关一起关闭")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        HapticRunner.log("intent 全部 关 开始")
        var okCount = 0
        var codes: [String] = []
        for i in 0..<3 {
            let (ok, code) = HapticRunner.apply(Int32(i), 0)
            if ok { okCount += 1 }
            codes.append(code)
        }
        let text = "全部触感 关 \(okCount)/3 · \(codes.joined(separator: ","))"
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - 自检

@available(iOS 16.0, *)
struct HapticSelfCheckIntent: AppIntent {
    static var title: LocalizedStringResource = "触感自检"
    static var description = IntentDescription("读三个触感开关在 cfprefsd / 磁盘 / byHost 三种来源里的真实值")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        var buf = [CChar](repeating: 0, count: 600)
        _ = HapticBridgeState(&buf, 600)
        let text = String(cString: buf)
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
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