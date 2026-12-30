#!/bin/sh
# iSmartAlarm Spot: plays a sound on the speaker. Usage: sound.sh [file.wav]   (16-bit mono 8000 Hz)
# The amplifier (GPIO 5) is on only while it plays. SPK_VOL = low | medium | high
XF=$(cd "$(dirname "$0")" && pwd)
CONF=${CONF:-$XF/config.txt}
G=/sys/class/gpio
RUN=/tmp/xf
f=${1:-/usr/share/notify/dang.wav}
[ -x $XF/bin/spot/play ] && [ -f "$f" ] || exit 1
case $(sed -n 's/^SPK_VOL=//p' "$CONF" 2>/dev/null | tr -d '\r' | head -n 1) in low) v=8 ;; high) v=15 ;; *) v=14 ;; esac
# one sound at a time; a lock left by a killed one is taken over
if ! mkdir $RUN/sound.lock 2>/dev/null; then
  read p 2>/dev/null < $RUN/sound.lock/pid; [ -n "$p" ] && kill -0 $p 2>/dev/null && exit 1
fi
echo $$ > $RUN/sound.lock/pid
trap 'echo 0 > $G/gpio5/value; rm -rf /tmp/xf/sound.lock' EXIT
trap 'exit 1' HUP INT TERM PIPE
[ -d $G/gpio5 ] || echo 5 > $G/export
echo out > $G/gpio5/direction; echo 1 > $G/gpio5/value
usleep 200000
$XF/bin/spot/play "$f" $v >/dev/null 2>&1
