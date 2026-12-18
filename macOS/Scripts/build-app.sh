#!/bin/bash
# Builds FFmpegFreeUI.app in dist/. If Helpers/ffmpeg exists (run fetch-ffmpeg.sh
# or build-ffmpeg.sh first), it is embedded under Contents/Helpers and the app is
# self-contained. Without it the app still runs and can use a custom/Homebrew FFmpeg.
#
# Usage:
#   Scripts/build-app.sh [release|debug]
#   CODESIGN_IDENTITY="Developer ID Application: ..." Scripts/build-app.sh release
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-release}"
cd "$ROOT"

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/FFmpegFreeUI"
if [ ! -x "$BIN" ]; then
  echo "错误: 找不到构建产物 $BIN" >&2
  exit 1
fi

DIST_DIR="$ROOT/dist"
APP="$DIST_DIR/FFmpegFreeUI.app"
CONTENTS="$APP/Contents"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"

cp "$BIN" "$CONTENTS/MacOS/FFmpegFreeUI"
chmod 755 "$CONTENTS/MacOS/FFmpegFreeUI"
printf 'APPL????' > "$CONTENTS/PkgInfo"

if [ -x "$ROOT/Helpers/ffmpeg" ]; then
  echo "==> 嵌入内置 FFmpeg"
  # Copy the helper directory, but keep only runtime pieces.
  cp -R "$ROOT/Helpers/." "$CONTENTS/Helpers/"
  rm -f "$CONTENTS/Helpers/.bundle-origins"
  rm -rf "$CONTENTS/Helpers/.DS_Store"
  # Codesign only tolerates signed code under Contents/Helpers. Move docs and
  # license texts to Resources so the helper directory stays code-only.
  if [ -d "$CONTENTS/Helpers/licenses" ]; then
    mkdir -p "$CONTENTS/Resources/FFmpegLicenses"
    cp -R "$CONTENTS/Helpers/licenses/." "$CONTENTS/Resources/FFmpegLicenses/"
    rm -rf "$CONTENTS/Helpers/licenses"
  fi
  rm -f "$CONTENTS/Helpers/"*.txt
else
  echo "警告: $ROOT/Helpers/ffmpeg 不存在；生成的 .app 将不包含内置 FFmpeg。"
  echo "      运行 Scripts/fetch-ffmpeg.sh 或 Scripts/build-ffmpeg.sh 后再构建即可内置。"
fi

# App icon (reuse the upstream PNG and build a complete .icns).
ICON_SRC="$ROOT/Resources/AppIcon.png"
if [ -f "$ICON_SRC" ] && command -v iconutil >/dev/null 2>&1; then
  ICONSET="$DIST_DIR/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/AppIcon.icns" >/dev/null
  rm -rf "$ICONSET"
fi

VERSION="6.6.12"
BUILD_NUMBER="1"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>FFmpegFreeUI</string>
    <key>CFBundleExecutable</key>
    <string>FFmpegFreeUI</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>top.ffmpegfreeui.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>FFmpegFreeUI</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.video</string>
    <key>LSArchitecturePriority</key>
    <array>
        <string>arm64</string>
    </array>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSMultipleInstancesProhibited</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
    <key>NSHumanReadableCopyright</key>
    <string>FFmpegFreeUI macOS port. Upstream project licensed under MIT; bundled FFmpeg and codecs under their respective licenses.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Movie</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.movie</string>
                <string>public.audiovisual-content</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Audio</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.audio</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST
/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$CONTENTS/Info.plist" >/dev/null

# Copy macOS-specific notices and the upstream MIT license.
if [ -f "$ROOT/THIRD-PARTY-NOTICES.txt" ]; then
  cp "$ROOT/THIRD-PARTY-NOTICES.txt" "$CONTENTS/Resources/THIRD-PARTY-NOTICES.txt"
elif [ -f "$ROOT/../THIRD-PARTY-NOTICES.txt" ]; then
  cp "$ROOT/../THIRD-PARTY-NOTICES.txt" "$CONTENTS/Resources/THIRD-PARTY-NOTICES.txt"
fi
if [ -f "$ROOT/../LICENSE.txt" ]; then
  cp "$ROOT/../LICENSE.txt" "$CONTENTS/Resources/LICENSE.txt"
fi

# Signing. Ad-hoc by default so the result launches from Finder on this Mac.
IDENTITY="${CODESIGN_IDENTITY:--}"
echo "==> 签名 (identity: $IDENTITY)"
# Hardened runtime enables library validation: every nested dylib must carry the
# same Team ID. That holds for a real Developer ID identity, but not for ad-hoc
# signatures (no Team ID), so ad-hoc local builds are signed without runtime.
sign_code() {
  local path="$1"
  if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$path" >/dev/null
  else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$path" >/dev/null
  fi
}
if [ -d "$CONTENTS/Helpers/lib" ]; then
  for dylib in "$CONTENTS/Helpers/lib/"*.dylib; do
    [ -f "$dylib" ] || continue
    sign_code "$dylib"
  done
fi
for helper in "$CONTENTS/Helpers/ffmpeg" "$CONTENTS/Helpers/ffprobe"; do
  if [ -f "$helper" ]; then
    sign_code "$helper"
  fi
done
sign_code "$CONTENTS/MacOS/FFmpegFreeUI"
sign_code "$APP"
codesign --verify --deep --strict "$APP"

echo "完成: $APP"
if [ -x "$CONTENTS/Helpers/ffmpeg" ]; then
  "$CONTENTS/Helpers/ffmpeg" -hide_banner -version | head -1
else
  echo "提示: 当前 .app 未内置 FFmpeg；它会查找自定义路径、Homebrew 或 /usr/bin。"
fi
