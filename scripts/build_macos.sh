#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

BUILD_DIR="$ROOT_DIR/build"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/WaterBuddy.app"
DMG_STAGE="$BUILD_DIR/dmg_stage"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"

rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$BUILD_DIR" "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$DMG_STAGE" "$ICONSET_DIR"

SDK="$(xcrun --show-sdk-path --sdk macosx)"
echo "Using macOS SDK: $SDK"
swiftc --version

echo "==> Generating AppIcon.icns from Resources/icons/icon_siamese.png"
cat > "$BUILD_DIR/make_icns.swift" << 'EOF'
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count == 3 else {
    fputs("Usage: make_icns.swift <src_png> <out_iconset_dir>\n", stderr)
    exit(1)
}
let srcURL = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2], isDirectory: true)

guard let srcImg = NSImage(contentsOf: srcURL) else {
    fputs("Failed to load source icon at \(srcURL.path)\n", stderr)
    exit(1)
}

func writeIcon(pixelSize: Int, fileName: String) {
    let w = pixelSize
    let h = pixelSize
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: w,
        pixelsHigh: h,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: w * 4,
        bitsPerPixel: 32
    ) else {
        fputs("Failed to create bitmap rep for \(fileName)\n", stderr)
        exit(1)
    }
    rep.size = NSSize(width: w, height: h)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        fputs("Failed to create graphics context for \(fileName)\n", stderr)
        exit(1)
    }
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high

    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()

    // Apple macOS Big Sur+ HIG inset (~84% body inside transparent canvas)
    let insetRatio: CGFloat = (pixelSize >= 64) ? 0.08 : 0.03
    let pad = CGFloat(w) * insetRatio
    let dst = NSRect(x: pad, y: pad, width: CGFloat(w) - pad * 2, height: CGFloat(h) - pad * 2)
    srcImg.draw(in: dst, from: .zero, operation: .sourceOver, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG for \(fileName)\n", stderr)
        exit(1)
    }
    do {
        try pngData.write(to: outDir.appendingPathComponent(fileName))
    } catch {
        fputs("Failed to write \(fileName): \(error)\n", stderr)
        exit(1)
    }
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, name) in specs {
    writeIcon(pixelSize: px, fileName: name)
}
EOF

swift "$BUILD_DIR/make_icns.swift" "$ROOT_DIR/Resources/icons/icon_siamese.png" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

echo "==> Compiling Swift sources (arm64 + x86_64 Universal Binary)"
SOURCES=("$ROOT_DIR"/Sources/*.swift)
swiftc -O -swift-version 5 \
    -target arm64-apple-macosx12.0 \
    -sdk "$SDK" \
    -framework AppKit \
    -framework CoreGraphics \
    -framework Foundation \
    "${SOURCES[@]}" \
    -o "$BUILD_DIR/WaterBuddy-arm64"

swiftc -O -swift-version 5 \
    -target x86_64-apple-macosx12.0 \
    -sdk "$SDK" \
    -framework AppKit \
    -framework CoreGraphics \
    -framework Foundation \
    "${SOURCES[@]}" \
    -o "$BUILD_DIR/WaterBuddy-x86_64"

lipo -create \
    -output "$APP_DIR/Contents/MacOS/WaterBuddy" \
    "$BUILD_DIR/WaterBuddy-arm64" \
    "$BUILD_DIR/WaterBuddy-x86_64"
chmod +x "$APP_DIR/Contents/MacOS/WaterBuddy"

echo "==> Copying Info.plist and Resources"
cp "$ROOT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
cp -R "$ROOT_DIR/Resources/sprites" "$APP_DIR/Contents/Resources/sprites"
cp -R "$ROOT_DIR/Resources/icons" "$APP_DIR/Contents/Resources/icons"

echo "==> Ad-hoc code signing WaterBuddy.app"
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "==> Binary info"
lipo -info "$APP_DIR/Contents/MacOS/WaterBuddy"
file "$APP_DIR/Contents/MacOS/WaterBuddy"
SPRITE_COUNT="$(find "$APP_DIR/Contents/Resources/sprites" -name '*.png' | wc -l | tr -d ' ')"
echo "Embedded sprite PNG count: $SPRITE_COUNT"

echo "==> Creating WaterBuddy-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$DIST_DIR/WaterBuddy-macOS.zip"

echo "==> Creating WaterBuddy-macOS.dmg"
cp -R "$APP_DIR" "$DMG_STAGE/WaterBuddy.app"
ln -s /Applications "$DMG_STAGE/Applications"
cat > "$DMG_STAGE/Mac首次打开说明.txt" << 'EOF'
WaterBuddy · macOS 三猫喝水桌宠 安装与首次打开说明
================================================

1. 安装方法
   将 WaterBuddy.app 拖入旁边的 Applications（应用程序）文件夹。

2. 首次打开（因为未购买苹果开发者签名）
   macOS 可能会提示“已损坏”或“无法验证开发者”。请按以下任一方式打开：

   方法 A（推荐）：
   - 在“应用程序”中找到 WaterBuddy，按住 Control 键点击（或右键点击）→ 选择“打开”
   - 在弹窗中再次点击“打开”即可，之后就能正常双击启动！

   方法 B（macOS 15 Sequoia 及以上）：
   - 先双击一次 WaterBuddy（会提示无法打开），点击“完成”
   - 打开“系统设置 → 隐私与安全性”，向下滚动找到 WaterBuddy 提示
   - 点击“仍要打开”，输入开机密码确认即可。

   方法 C（终端一条命令解除隔离标记）：
   xattr -cr /Applications/WaterBuddy.app

3. 小提示
   - 启动后小猫会出现在屏幕右下角（程序坞上方），屏幕右上角菜单栏会出现圆圆的小猫图标。
   - 双击小猫或点击菜单栏图标可打开“喝水记录与设置”面板，可自由切换：
     小暹罗 / 英短蓝猫 / 小布偶 × 软萌绘本风 / 写实真猫风！
   - 无需任何系统权限（不需要辅助功能、屏幕录制等权限）。
   - 支持 Apple Silicon（M1/M2/M3/M4）和 Intel Mac，要求 macOS 12.0 及以上。
EOF

hdiutil create \
    -volname "WaterBuddy" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DIST_DIR/WaterBuddy-macOS.dmg"

echo "==> Done!"
ls -lh "$DIST_DIR"
