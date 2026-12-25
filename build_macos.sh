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
CONSTVALS="$B/HapticIntents.swiftconstvalues"
cat > "$B/protocols.txt" <<'PLIST'
AppIntents.AppIntent
AppIntents.AppEnum
AppIntents.AppEntity
AppIntents.AppShortcut
AppIntents.AssistantIntent
AppIntents.EntityQuery
PLIST
xcrun --sdk iphoneos swiftc -frontend -help-hidden 2>&1 | grep -i 'const-value' | head -5 | sed 's/^/  help: /' || true

xcrun --sdk iphoneos swiftc -target "$TARGET" -sdk "$SDK" \
  -parse-as-library -O -import-objc-header src/HapticBridge.h \
  -Xfrontend -emit-const-values-path -Xfrontend "$CONSTVALS" \
  -Xfrontend -const-gather-protocols-list -Xfrontend "$B/protocols.txt" \
  -c src/HapticIntents.swift -o "$B/HapticIntents.o"
echo "  ok HapticIntents.swift"
ls -l "$CONSTVALS" 2>/dev/null | sed 's/^/  /' || echo "  (没有 const values 文件)"
echo "$CONSTVALS" > "$B/constvals.txt"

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

echo "== App Intents 元数据"
XCV=$(xcodebuild -version | awk '/Build version/{print $3}')
TOOLCHAIN=$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain
echo "xcode-version=$XCV toolchain=$TOOLCHAIN"
echo "src/HapticIntents.swift" > "$B/srcs.txt"
: > "$B/constvals.txt"
xcrun appintentsmetadataprocessor \
  --output "$APP" \
  --toolchain-dir "$TOOLCHAIN" \
  --module-name HapticSwitcher \
  --sdk-root "$SDK" \
  --xcode-version "$XCV" \
  --platform-family iOS \
  --deployment-target 14.0 \
  --target-triple arm64-apple-ios14.0 \
  --source-file-list "$B/srcs.txt" \
  --swift-const-vals-list "$B/constvals.txt" \
  --force 2>&1 | tail -30

if [ ! -e "$APP/Metadata.appintents" ]; then
  echo "ERROR: Metadata.appintents 未生成"
  exit 1
fi
echo "  Metadata.appintents OK"

echo "== 检查产物"
find "$APP" -maxdepth 3 -name "*.appintents" -o -maxdepth 3 -name "Metadata.appintents" | sed 's/^/  /'
ls -la "$APP" | sed 's/^/  /'

echo "== 打包 zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/HapticSwitcher.app.zip"
ls -lh "$OUT"