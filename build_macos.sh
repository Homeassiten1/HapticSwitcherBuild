#!/bin/bash
# 在 macOS runner 上用 Xcode 工具链编译 HapticSwitcher.app（含 App Intents 元数据）
set -euo pipefail
cd "$(dirname "$0")"

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
TARGET=arm64-apple-ios14.0
B=build
OUT=out
APP="$OUT/Payload/HapticSwitcher.app"

rm -rf "$B" "$OUT"
mkdir -p "$B" "$APP"

echo "== 环境"
xcodebuild -version || true
echo "SDK=$SDK"
xcrun --sdk iphoneos --find swiftc || true

echo "== 编译 Objective-C"
for f in src/*.m; do
  xcrun --sdk iphoneos clang -target "$TARGET" -isysroot "$SDK" \
    -fobjc-arc -fblocks -O2 -Isrc -c "$f" -o "$B/$(basename "${f%.m}").o"
  echo "  ok $(basename "$f")"
done

echo "== 编译 Swift App Intents"
xcrun --sdk iphoneos swiftc -target "$TARGET" -sdk "$SDK" \
  -parse-as-library -O -import-objc-header src/HapticBridge.h \
  -c src/HapticIntents.swift -o "$B/HapticIntents.o"
echo "  ok HapticIntents.swift"

echo "== 链接（用 swiftc 驱动，自动带上 Swift 运行库）"
xcrun --sdk iphoneos swiftc -target "$TARGET" -sdk "$SDK" \
  -o "$B/HapticSwitcher" "$B"/*.o \
  -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore
file "$B/HapticSwitcher"

echo "== 组装 .app"
cp "$B/HapticSwitcher" "$APP/HapticSwitcher"
cp Info.plist "$APP/Info.plist"
printf 'APPL????' > "$APP/PkgInfo"
sips -z 120 120 icon.png --out "$APP/AppIcon60x60@2x.png" >/dev/null
sips -z 180 180 icon.png --out "$APP/AppIcon60x60@3x.png" >/dev/null

echo "== App Intents 元数据工具"
xcrun appintentsmetadataprocessor --help 2>&1 | head -80 || true

echo "== 生成 Metadata.appintents"
set +e
xcrun appintentsmetadataprocessor \
  --output "$APP" \
  --module-name HapticSwitcher \
  --binary-file "$APP/HapticSwitcher" \
  --source-files src/HapticIntents.swift 2>&1 | tail -40
set -e

echo "== 检查产物"
find "$APP" -maxdepth 3 -name "*.appintents" -o -maxdepth 3 -name "Metadata.appintents" | sed 's/^/  /'
ls -la "$APP" | sed 's/^/  /'

echo "== 打包 zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/HapticSwitcher.app.zip"
ls -lh "$OUT"