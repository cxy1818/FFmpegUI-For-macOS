#!/bin/bash
# Reproducible FFmpeg build for the macOS app.
#
# Prerequisites: Xcode command line tools, Homebrew, pkgconf, nasm, and the
# dependency formulae below. The resulting binaries are collected together with
# their dylibs into Helpers/ by bundle-ffmpeg.sh; they are signed ad-hoc here and
# re-signed with your Developer ID by Scripts/sign-notarize.sh.
#
# Usage:
#   FFMPEG_VERSION=9.1 Scripts/build-ffmpeg.sh
#
# When you redistribute a build made with --enable-gpl (x264/x265), publish the
# corresponding FFmpeg source archive and your build script, and ship the license
# texts in Helpers/licenses. Keep Helpers/FFMPEG-BUILD-INFO.txt with the release.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FFMPEG_VERSION="${FFMPEG_VERSION:-9.1}"
WORK="${FFMPEG_BUILD_DIR:-$ROOT/.ffmpeg-build}"
PREFIX="$WORK/prefix"
HELPERS="$ROOT/Helpers"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"

if ! command -v brew >/dev/null 2>&1; then
  echo "错误: 构建脚本使用 Homebrew 提供第三方编码库，请先安装 Homebrew。" >&2
  exit 1
fi

echo "==> 检查构建依赖"
BREW_DEPS=(pkgconf nasm x264 x265 svt-av1 aom libvpx opus lame libvorbis libass freetype harfbuzz fribidi fontconfig libwebp zimg)
MISSING=()
for formula in "${BREW_DEPS[@]}"; do
  if ! brew list --versions "$formula" >/dev/null 2>&1; then
    MISSING+=("$formula")
  fi
done
if [ "${#MISSING[@]}" -gt 0 ]; then
  echo "==> 安装缺失依赖: ${MISSING[*]}"
  brew install "${MISSING[@]}"
fi

mkdir -p "$WORK"
cd "$WORK"

TARBALL="ffmpeg-$FFMPEG_VERSION.tar.xz"
URL="https://ffmpeg.org/releases/$TARBALL"
if [ ! -f "$TARBALL" ]; then
  echo "==> 下载 $URL"
  curl -fL --retry 3 -o "$TARBALL" "$URL"
fi

# Optional pin: set FFMPEG_SHA256 to the published checksum of the tarball.
if [ -n "${FFMPEG_SHA256:-}" ]; then
  ACTUAL="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
  if [ "$ACTUAL" != "$FFMPEG_SHA256" ]; then
    echo "错误: $TARBALL SHA-256 不匹配: $ACTUAL" >&2
    exit 1
  fi
  echo "$ACTUAL  $TARBALL" > "$TARBALL.sha256"
else
  shasum -a 256 "$TARBALL" | tee "$TARBALL.sha256"
  echo "提示: 发布构建时请把上面的 SHA-256 固定到 FFMPEG_SHA256 环境变量。"
fi

SRC_DIR="$WORK/ffmpeg-$FFMPEG_VERSION"
if [ ! -d "$SRC_DIR" ]; then
  echo "==> 解压源码"
  tar -xf "$TARBALL"
fi

cd "$SRC_DIR"
echo "==> 配置 FFmpeg $FFMPEG_VERSION"
# The flags below intentionally stay close to the encoder matrix in the app.
# libvmaf / libjxl / openjpeg are not required for the first release.
./configure \
  --prefix="$PREFIX" \
  --disable-doc \
  --disable-debug \
  --enable-gpl \
  --enable-version3 \
  --enable-videotoolbox \
  --enable-audiotoolbox \
  --enable-libx264 \
  --enable-libx265 \
  --enable-libsvtav1 \
  --enable-libaom \
  --enable-libvpx \
  --enable-libopus \
  --enable-libmp3lame \
  --enable-libvorbis \
  --enable-libass \
  --enable-libfreetype \
  --enable-libharfbuzz \
  --enable-libfribidi \
  --enable-libfontconfig \
  --enable-libwebp \
  --enable-libzimg \
  --extra-cflags="-I$(brew --prefix)/include" \
  --extra-ldflags="-L$(brew --prefix)/lib"

echo "==> 编译 (-j$JOBS)"
make -j"$JOBS"
make install

echo "==> 打包二进制与动态库"
"$ROOT/Scripts/bundle-ffmpeg.sh" "$PREFIX/bin/ffmpeg" "$HELPERS"

mkdir -p "$HELPERS/licenses"
cp "$SRC_DIR/COPYING.GPLv3" "$HELPERS/licenses/FFmpeg-COPYING.GPLv3.txt" 2>/dev/null || true
cp "$SRC_DIR/COPYING.LGPLv3" "$HELPERS/licenses/FFmpeg-COPYING.LGPLv3.txt" 2>/dev/null || true
cp "$TARBALL.sha256" "$HELPERS/licenses/ffmpeg-$FFMPEG_VERSION.tar.xz.sha256"
{
  echo "FFmpeg $FFMPEG_VERSION source build"
  echo "Source: $URL"
  cat "$TARBALL.sha256"
  echo
  "$HELPERS/ffmpeg" -hide_banner -version | head -12
  echo
  echo "Configured with --enable-gpl --enable-version3 and third-party libraries from Homebrew."
  echo "Third-party licenses: see Helpers/licenses and the corresponding formula COPYING files."
} > "$HELPERS/FFMPEG-BUILD-INFO.txt"

echo "完成: $HELPERS/ffmpeg"
