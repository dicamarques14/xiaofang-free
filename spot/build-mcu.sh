#!/usr/bin/env bash
# Builds the watchdog program: src/mcu.c -> card/xiaofang/bin/spot/mcu. First builds it for the PC and tests it
# against a simulated microcontroller (test-mcu.py, about 45 s). Same toolchain as build-video.sh, in ~/xf-tc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tc=$HOME/xf-tc/armv5-eabi--uclibc--stable-2026.08-1/bin/arm-linux
[ -x "$tc-gcc" ] || { echo "toolchain missing: run build-video.sh once"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "${w:?}"' EXIT
gcc -Os -std=gnu99 -Wall -Wextra -o "$w/mcu" "$here/src/mcu.c"
gcc -Os -std=gnu99 -Wall -Wextra -DMS_START=4294964296u -o "$w/mcu-wrap" "$here/src/mcu.c"      # the clock wraps after 3 s
gcc -Os -std=gnu99 -Wall -Wextra -DMS_START=2147480648u -o "$w/mcu-sign" "$here/src/mcu.c"      # and changes sign after 3 s
bash "$here/test-night.sh"
for b in mcu-wrap mcu-sign; do python3 "$here/test-mcu.py" "$w/$b" > "$w/$b.txt" & done
python3 "$here/test-mcu.py" "$w/mcu"
for j in $(jobs -p); do wait "$j" || { cat "$w"/mcu-*.txt; exit 1; }; done; echo "same tests with a wrapping clock: PASS"
out=$here/card/xiaofang/bin/spot/mcu
"$tc-gcc" -static -Os -std=gnu99 -Wall -Wextra -o "$out.new" "$here/src/mcu.c"
# this libc's time functions use 64-bit calls that the camera's kernel does not have, and fail without a word: none in our code
"$tc-gcc" -c -Os -std=gnu99 -o "$w/mcu.o" "$here/src/mcu.c"
if "$tc-nm" -u "$w/mcu.o" | grep -wE 'clock_gettime|gettimeofday|time|nanosleep|clock_nanosleep|usleep|sleep|select|pselect|ppoll'; then rm -f "$out.new"; echo "FAIL: these do not work on the camera"; exit 1; fi
"$tc-strip" "$out.new"; mv "$out.new" "$out"
ls -l "$out"
