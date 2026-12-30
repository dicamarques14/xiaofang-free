#!/usr/bin/env bash
# Run from the PC: builds the small player, then tests the speaker and the two status lights over SSH.
#   bash test-speaker-led.sh [camera address] [volume 0-31]
# Everything goes to the camera's memory (/tmp); its flash is not touched.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ip=${1:?give the camera address}; vol=${2:-14}
case $vol in ''|*[!0-9]*) echo "volume must be a number, 0 to 31"; exit 2 ;; esac
tc=$HOME/xf-tc/armv5-eabi--uclibc--stable-2026.08-1/bin/arm-linux
[ -x "$tc-gcc" ] || { echo "toolchain missing: run build-video.sh once"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
"$tc-gcc" -static -Os -std=gnu99 -Wall -Wextra -o "$w/play" "$here/src/play.c"
"$tc-strip" "$w/play"

cat > "$w/run.sh" <<'EOF'
G=/sys/class/gpio
D=/usr/share/notify/EN
vol=$1
trap 'exit 1' HUP INT TERM PIPE   # a dropped connection must still run the EXIT traps below
# prepares a pin as output and remembers how it was; $1 = pin
take() {
  [ -d $G/gpio$1 ] || echo $1 > $G/export 2>/dev/null
  dir=$(cat $G/gpio$1/direction 2>/dev/null) || { echo "GPIO $1: not available"; return 1; }
  val=$(cat $G/gpio$1/value)
  echo "GPIO $1 was: $dir $val"
}
give() { echo $val > $G/gpio$1/value; [ "$dir" = in ] && echo in > $G/gpio$1/direction; }

echo "== health"
uptime
free | sed -n 1,2p
df /etc | tail -n 1
iwconfig wlan0 2>/dev/null | grep -o 'Signal level.*'
for p in mcu.sh ir-led.sh; do ps | grep -q "[${p%${p#?}}]${p#?}" && echo "$p running" || echo "$p NOT running"; done
pidof video >/dev/null && echo "video running" || echo "video NOT running"

echo "== speaker: listen"
if take 5; then
  trap 'give 5' EXIT
  echo out > $G/gpio5/direction; echo 1 > $G/gpio5/value
  usleep 200000
  for f in init_ok connect_wifi_ok; do echo "-- $f.wav"; /tmp/xft/play $D/$f.wav $vol; done
  give 5; trap - EXIT
fi

echo "== lights: watch the front of the camera"
l3=$(cat /tmp/xf/led 2>/dev/null); echo "light mode now: ${l3:-unknown}"
sleep 2
gpio_led -n 3 -m 1 -v 0 >/dev/null
trap 'gpio_led -n 3 -m 1 -v 0 >/dev/null' EXIT
echo ">> light A (GPIO 3) ON for 5 s"; gpio_led -n 3 -m 1 -v 1 >/dev/null; sleep 5
echo ">> light A off";                 gpio_led -n 3 -m 1 -v 0 >/dev/null; trap - EXIT; sleep 2
if take 6; then
  trap 'give 6' EXIT
  echo out > $G/gpio6/direction
  echo ">> light B (GPIO 6) ON for 5 s"; echo 1 > $G/gpio6/value; sleep 5
  echo ">> light B off";                 echo 0 > $G/gpio6/value; sleep 2
  give 6; trap - EXIT
fi
[ "$l3" = orange ] && gpio_led -n 3 -m 1 -v 1 >/dev/null
echo "== done"
EOF

tar -C "$w" --format=ustar --owner=0 --group=0 -cf "$w/t.tar" play run.sh
ssh "root@$ip" "rm -rf /tmp/xft; mkdir /tmp/xft && tar -xf - -C /tmp/xft && chmod 755 /tmp/xft/play && sh /tmp/xft/run.sh $vol </dev/null; rm -rf /tmp/xft" < "$w/t.tar"
