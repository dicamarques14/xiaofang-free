#!/usr/bin/env bash
# Builds only the Spot video program: src/video.c -> card/xiaofang/bin/spot/video
# Uses the same Bootlin toolchain as xiaofang-free (82 MB download, first run only), kept in ~/xf-tc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
name=armv5-eabi--uclibc--stable-2026.08-1
url=https://toolchains.bootlin.com/downloads/releases/toolchains/armv5-eabi/tarballs/$name
tc=$HOME/xf-tc/$name/bin/arm-linux
if [ ! -x "$tc-gcc" ]; then
  mkdir -p "$HOME/xf-tc"; cd "$HOME/xf-tc"
  curl -fL -o "$name.tar.xz" "$url.tar.xz"
  curl -fsSL -o "$name.sha256" "$url.sha256"
  sha256sum -c "$name.sha256"
  tar -xf "$name.tar.xz"
fi
mkdir -p "$here/card/xiaofang/bin/spot"
out=$here/card/xiaofang/bin/spot/video
"$tc-gcc" -static -Os -std=gnu99 -Wall -Wextra -Wno-unused-parameter -o "$out" "$here/src/video.c" -lpthread
"$tc-strip" "$out"
file "$out"
echo "built: $out"
