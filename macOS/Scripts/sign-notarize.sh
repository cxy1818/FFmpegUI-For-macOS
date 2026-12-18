#!/bin/bash
# Signs the built app with a Developer ID Application certificate, notarizes it
# and creates a distributable DMG.
#
# Prerequisites:
#   xcrun notarytool store-credentials "ffmpegfreeui-notary" \
#       --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"
#
# Usage:
#   CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="ffmpegfreeui-notary" Scripts/sign-notarize.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/FFmpegFreeUI.app"
IDENTITY="${CODESIGN_IDENTITY:?请设置 CODESIGN_IDENTITY 为 Developer ID Application 证书}"
NOTARY_PROFILE="${NOTARY_PROFILE:?请设置 NOTARY_PROFILE 为 notarytool 凭据名}"

if [ ! -d "$APP" ]; then
  echo "错误: 找不到 $APP，请先运行 Scripts/build-app.sh release" >&2
  exit 1
fi

echo "==> 使用 Developer ID 重新签名嵌套组件"
if [ -d "$APP/Contents/Helpers/lib" ]; then
  for dylib in "$APP/Contents/Helpers/lib/"*.dylib; do
    [ -f "$dylib" ] && codesign --force --options runtime --timestamp --sign "$IDENTITY" "$dylib"
  done
fi
for helper in "$APP/Contents/Helpers/ffmpeg" "$APP/Contents/Helpers/ffprobe"; do
  [ -f "$helper" ] && codesign --force --options runtime --timestamp --sign "$IDENTITY" "$helper"
done
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/MacOS/FFmpegFreeUI"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> 打包上传公证"
ZIP="$ROOT/dist/FFmpegFreeUI-notarize.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=4 "$APP"

echo "==> 生成 DMG"
DMG="$ROOT/dist/FFmpegFreeUI-6.6.12-macOS-arm64.dmg"
rm -f "$DMG"
STAGE="$ROOT/dist/dmg-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "FFmpegFreeUI" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE" "$ZIP"
echo "完成: $DMG"
echo "提示: 签名 DMG 后可再次用 notarytool 提交 DMG 并 staple，以支持直接分发磁盘映像。"
