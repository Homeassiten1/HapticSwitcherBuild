# HapticSwitcher 构建仓库

用途：在 GitHub Actions 的 macOS runner 上用 Xcode 工具链编译 `触感开关`（TrollStore App），
重点是生成 App Intents 元数据（`Metadata.appintents`），让「快捷指令」里出现原生动作。

产物：`HapticSwitcher.app.zip`（Actions artifact），回到 Linux 侧用 ldid 签名并打包成 .tipa。

## 目录
- `src/` Objective-C 源码（UI、偏好读写、URL Scheme）+ `HapticIntents.swift`（App Intents）+ `HapticBridge.h/.m`（给 Swift 调的 C 入口）
- `build_macos.sh` 编译脚本
- `.github/workflows/ios.yml` 工作流
- `Info.plist` / `entitlements.plist` / `icon.png`

## 动作
- `设置触感开关`：参数「哪个开关」(响铃/静音/系统) + 「设置为」(开/关/切换)
- `全部触感开关`：参数「设置为」(开/关/切换)
