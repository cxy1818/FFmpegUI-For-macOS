#!/bin/bash
# Developer convenience: use Homebrew's FFmpeg (with VideoToolbox, AudioToolbox,
# x264, x265, SVT-AV1, Opus, LAME, ...) and bundle it into Helpers/ so the .app
# runs without Homebrew at runtime. Release builds should prefer build-ffmpeg.sh
# so the exact source/version and GPL obligations are under your control.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HELPERS="$ROOT/Helpers"

if ! command -v brew >/dev/null 2>&1; then
  echo "错误: 未找到 Homebrew。请先安装 Homebrew，或运行 Scripts/build-ffmpeg.sh 从源码构建。" >&2
  exit 1
fi

if ! brew list --versions ffmpeg >/dev/null 2>&1; then
  echo "==> 正在通过 Homebrew 安装 ffmpeg…"
  brew install ffmpeg
fi

FFMPEG_PREFIX="$(brew --prefix ffmpeg)"
FFMPEG_BIN="$FFMPEG_PREFIX/bin/ffmpeg"

echo "==> 打包 FFmpeg 到 $HELPERS"
"$ROOT/Scripts/bundle-ffmpeg.sh" "$FFMPEG_BIN" "$HELPERS"

# Keep license notices next to the bundled binary.
mkdir -p "$HELPERS/licenses"
if [ -f "$FFMPEG_PREFIX/COPYING.GPLv3" ]; then
  cp "$FFMPEG_PREFIX/COPYING.GPLv3" "$HELPERS/licenses/FFmpeg-COPYING.GPLv3.txt"
fi
if [ -f "$FFMPEG_PREFIX/COPYING.LGPLv3" ]; then
  cp "$FFMPEG_PREFIX/COPYING.LGPLv3" "$HELPERS/licenses/FFmpeg-COPYING.LGPLv3.txt"
fi
{
  echo "Bundled from Homebrew FFmpeg (development convenience build)."
  echo "Source and exact license obligations: https://ffmpeg.org / https://github.com/Homebrew/homebrew-core"
  echo "Installed formula prefix: $FFMPEG_PREFIX"
  "$HELPERS/ffmpeg" -hide_banner -version | head -8
  echo
  echo "Configuration:"
  "$HELPERS/ffmpeg" -hide_banner -version | grep '^configuration:' || true
} > "$HELPERS/FFMPEG-BUILD-INFO.txt"

echo "完成。现在可以运行 Scripts/build-app.sh 生成带内置 FFmpeg 的 .app。"
