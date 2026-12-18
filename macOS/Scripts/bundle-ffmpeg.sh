#!/bin/bash
# Copies ffmpeg, ffprobe and every non-system dylib they depend on into a
# self-contained helper directory, rewrites load commands to @loader_path and
# ad-hoc signs the result. Usage:
#   Scripts/bundle-ffmpeg.sh /path/to/ffmpeg Helpers
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "用法: $0 <ffmpeg 可执行文件> <输出目录>" >&2
  exit 2
fi

FFMPEG_SRC="$1"
OUT_DIR="$2"
FFPROBE_SRC="$(dirname "$FFMPEG_SRC")/ffprobe"

if [ ! -x "$FFMPEG_SRC" ]; then
  echo "错误: $FFMPEG_SRC 不是可执行文件" >&2
  exit 1
fi
if [ ! -x "$FFPROBE_SRC" ]; then
  echo "错误: 同目录下没有 ffprobe: $FFPROBE_SRC" >&2
  exit 1
fi

realpath_py() {
  python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"
}

FFMPEG_REAL="$(realpath_py "$FFMPEG_SRC")"
FFPROBE_REAL="$(realpath_py "$FFPROBE_SRC")"

mkdir -p "$OUT_DIR"
rm -rf "$OUT_DIR/lib"
mkdir -p "$OUT_DIR/lib"
rm -f "$OUT_DIR/ffmpeg" "$OUT_DIR/ffprobe" "$OUT_DIR/.bundle-origins"

cp "$FFMPEG_REAL" "$OUT_DIR/ffmpeg"
cp "$FFPROBE_REAL" "$OUT_DIR/ffprobe"
chmod u+w "$OUT_DIR/ffmpeg" "$OUT_DIR/ffprobe"

ORIGINS="$OUT_DIR/.bundle-origins"
TARGETS=("$OUT_DIR/ffmpeg" "$OUT_DIR/ffprobe")

rewrite_target() {
  local target="$1"
  local in_lib=0
  if [ "$(dirname "$target")" = "$OUT_DIR/lib" ]; then in_lib=1; fi

  local deps
  deps="$(otool -L "$target" | tail -n +2 | awk '{print $1}')"
  local dep
  while IFS= read -r dep; do
    [ -z "$dep" ] && continue
    case "$dep" in
      /System/*|/usr/lib/*|/Library/Apple/*|@*) continue ;;
    esac

    local base
    base="$(basename "$dep")"
    local dest="$OUT_DIR/lib/$base"
    local link="@loader_path/lib/$base"
    if [ "$in_lib" = "1" ]; then link="@loader_path/$base"; fi

    # Rewrite the load command in the referring file first.
    install_name_tool -change "$dep" "$link" "$target"

    if [ ! -f "$dest" ]; then
      local real
      real="$(realpath_py "$dep")"
      if grep -q "^$base	" "$ORIGINS" 2>/dev/null; then
        local existing
        existing="$(grep "^$base	" "$ORIGINS" | head -1 | cut -f2)"
        if [ "$existing" != "$real" ]; then
          echo "错误: 两个不同来源的 dylib 同名 ($base): $existing 与 $real" >&2
          exit 1
        fi
      fi
      cp "$real" "$dest"
      chmod u+w "$dest"
      # Give the copied dylib a relocatable install name as well; otherwise its
      # LC_ID_DYLIB still points at the build machine's Homebrew prefix.
      install_name_tool -id "@loader_path/$base" "$dest"
      printf '%s\t%s\n' "$base" "$real" >> "$ORIGINS"
    fi
  done <<< "$deps"
}

# Breadth-first walk over binaries and the dylibs we copy.
while true; do
  before="${#TARGETS[@]}"
  i=0
  while [ "$i" -lt "${#TARGETS[@]}" ]; do
    rewrite_target "${TARGETS[$i]}"
    i=$((i + 1))
  done
  # Add newly copied dylibs to the work list.
  for dylib in "$OUT_DIR/lib/"*.dylib; do
    [ -f "$dylib" ] || continue
    found=0
    for t in "${TARGETS[@]}"; do
      if [ "$t" = "$dylib" ]; then found=1; break; fi
    done
    if [ "$found" = "0" ]; then TARGETS+=("$dylib"); fi
  done
  if [ "${#TARGETS[@]}" = "$before" ]; then
    # The newly appended entries (if any) are processed by the next pass; when
    # none were appended, every copied dylib has already had its deps rewritten.
    break
  fi
  # If the only appended entries were the dylibs we just discovered, loop once more.
  if [ "${#TARGETS[@]}" -gt "$before" ]; then continue; fi
done

# The loop above appends new dylibs and breaks only after a pass adds nothing.
# Verify that no Homebrew/local absolute dependency remains.
if otool -L "$OUT_DIR/ffmpeg" "$OUT_DIR/ffprobe" "$OUT_DIR/lib/"*.dylib 2>/dev/null | grep -E '^[[:space:]]+/(opt/homebrew|usr/local|Users)/' ; then
  echo "错误: 仍存在未重写的绝对依赖路径" >&2
  exit 1
fi

# arm64 requires valid code signatures after install_name_tool modifies a Mach-O.
for binary in "$OUT_DIR/ffmpeg" "$OUT_DIR/ffprobe" "$OUT_DIR/lib/"*.dylib; do
  [ -f "$binary" ] || continue
  codesign --force --sign - --timestamp=none "$binary" >/dev/null
done

printf 'ffmpeg: '; "$OUT_DIR/ffmpeg" -hide_banner -version | head -1
printf 'ffprobe: '; "$OUT_DIR/ffprobe" -hide_banner -version | head -1
echo "已把 $(find "$OUT_DIR/lib" -name '*.dylib' | wc -l | tr -d ' ') 个 dylib 打包到 $OUT_DIR"
rm -f "$ORIGINS"
