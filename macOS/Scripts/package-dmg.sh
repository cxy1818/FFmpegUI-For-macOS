#!/bin/bash
# Builds FFmpegFreeUI.app, wraps it into a drag-to-Applications DMG, verifies the
# image and writes a SHA-256 checksum next to it.
#
# Usage:
#   Scripts/package-dmg.sh                 # build + package
#   SKIP_BUILD=1 Scripts/package-dmg.sh    # package the already built .app
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  "$ROOT/Scripts/build-app.sh" release
fi

APP="$ROOT/dist/FFmpegFreeUI.app"
if [ ! -d "$APP" ]; then
  echo "错误: 找不到 $APP，请先运行 Scripts/build-app.sh release" >&2
  exit 1
fi

PLIST="$APP/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  echo "错误: 当前打包脚本只面向 Apple Silicon（arm64），检测到 $ARCH" >&2
  exit 1
fi

DMG_NAME="FFmpegFreeUI-macOS-${VERSION}-${ARCH}.dmg"
DMG="$ROOT/dist/$DMG_NAME"
VOLNAME="FFmpegFreeUI macOS $VERSION"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/ffmpegfreeui-dmg.XXXXXX")"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

echo "==> 准备 DMG 内容"
ditto "$APP" "$STAGE/FFmpegFreeUI.app"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/首次启动说明（必读）.txt" <<TXT
FFmpegFreeUI macOS ${VERSION} — 首次启动说明
================================================

这是 FFmpegFreeUI（3FUI）的非官方 macOS 原生 Swift 重写版。
源项目：https://github.com/Lake1059/FFmpegFreeUI （Windows 原版，MIT，感谢原作者与贡献者）
本仓库：https://github.com/cxy1818/FFmpegFreeUI-macOS

安装
----
1. 把 FFmpegFreeUI 拖到右侧的 Applications（应用程序）文件夹。
2. 打开“应用程序”，找到 FFmpegFreeUI。

首次打开（重要）
----------------
本安装包使用 ad-hoc 本地签名，未经过 Apple Developer ID 公证。
从网络下载后，macOS 可能会提示“无法验证开发者”或“已损坏，无法打开”。这不是文件损坏，而是 Gatekeeper 对未公证应用的隔离提示。

方法一：在“应用程序”中右键点击 FFmpegFreeUI → 选择“打开” → 在弹窗中再次点击“打开”。
方法二：如果仍提示“已损坏”或无法验证，请打开“终端”执行：
  xattr -dr com.apple.quarantine /Applications/FFmpegFreeUI.app
然后再打开应用。

系统要求
--------
- Apple Silicon Mac（M1 / M2 / M3 / M4 等 arm64；不支持 Intel Mac）
- macOS 14 Sonoma 或更新版本

内置 FFmpeg
-----------
应用已内置 FFmpeg 9.1 与 ffprobe（含 VideoToolbox / AudioToolbox / x264 / x265 / SVT-AV1 / libaom / VP9 / Opus / LAME / VMAF 等），不需要安装 Homebrew 或额外解码器。

Whisper 字幕
------------
Whisper 模型不随应用分发，请从 https://huggingface.co/ggerganov/whisper.cpp/tree/main 下载 ggml-*.bin。
推荐的 whisper-cli 后端需要另行安装 whisper.cpp（例如：brew install whisper.cpp），然后在“Whisper 字幕”页指定模型文件。

隐私与数据
----------
应用不联网、不收集遥测。设置、预设、队列与日志只保存在当前用户的：
  ~/Library/Application Support/FFmpegFreeUI
  ~/Library/Logs/FFmpegFreeUI

致谢
----
感谢 Lake1059 与 FFmpegFreeUI 全体贡献者开源了优秀的 Windows 专业压制工作站与工作流；
感谢 FFmpeg、x264、x265、SVT-AV1、libaom、libvpx、Opus、LAME、libass、whisper.cpp 等开源项目，
以及 Homebrew 提供的构建生态和 Apple 的 SwiftUI / VideoToolbox / AudioToolbox / IOKit 框架。

许可
----
应用自身代码：MIT。内置 FFmpeg 含 GPL 组件（x264/x265），按 GPL 分发；
许可文本与第三方声明位于 FFmpegFreeUI.app/Contents/Resources/。
TXT

echo "==> 生成 DMG ($DMG_NAME)"
rm -f "$DMG" "$DMG.sha256"
hdiutil create \
  -volname "$VOLNAME" \
  -srcfolder "$STAGE" \
  -ov -format UDZO \
  "$DMG" >/dev/null

echo "==> 校验 DMG"
hdiutil verify "$DMG" >/dev/null
(cd "$ROOT/dist" && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256")

echo "完成:"
echo "  $DMG"
echo "  $DMG.sha256"
echo "  $(cat "$DMG.sha256")"
echo "  $(du -h "$DMG" | awk '{print $1}')"
