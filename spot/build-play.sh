#!/usr/bin/env bash
# Builds the speaker player: src/play.c -> card/xiaofang/bin/spot/play. Uses the toolchain that build-video.sh keeps in ~/xf-tc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tc=$HOME/xf-tc/armv5-eabi--uclibc--stable-2026.08-1/bin/arm-linux
[ -x "$tc-gcc" ] || { echo "toolchain missing: run build-video.sh once"; exit 1; }
out=$here/card/xiaofang/bin/spot/play
"$tc-gcc" -static -Os -std=gnu99 -Wall -Wextra -o "$out" "$here/src/play.c"
"$tc-strip" "$out"
ls -l "$out"
