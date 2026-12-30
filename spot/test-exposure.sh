#!/usr/bin/env bash
# Run from the PC: measures the image gain in light, in the dark and in the dark with the IR LEDs on. Takes about 40 s.
#   bash test-exposure.sh [camera address]
# The numbers set GAIN_NIGHT and GAIN_DAY in card/xiaofang/ir-led.sh. Nothing is written to the camera's flash.
set -euo pipefail
ip=${1:?give the camera address}
ssh "root@$ip" 'cat > /tmp/etest.sh && sh /tmp/etest.sh </dev/null; rm -f /tmp/etest.sh' <<'EOF'
G=/sys/class/gpio
trap 'exit 1' HUP INT TERM PIPE
[ -d $G/gpio11 ] || echo 11 > $G/export
old=$(cat $G/gpio11/value)
trap 'echo $old > $G/gpio11/value' EXIT
echo out > $G/gpio11/direction   # also switches the IR LEDs off
look() { # look NAME TIMES: one line every 2 s
  n=0
  while [ $n -lt $2 ]; do
    l=; for f in gain exp_time absy fps; do x=; read x 2>/dev/null < /proc/isp/ae/$f && l="$l $f=$x"; done
    echo "$1:$l"; n=$((n + 1)); sleep 2
  done
}
echo "camera on for $(cut -d. -f1 /proc/uptime) s; readings: $(ls /proc/isp/ae | tr '\n' ' ')"
echo ">> leave it lit";                                    look light 4
echo ">> COVER the lens with something dark, keep it there"; sleep 3; look dark 5
echo ">> IR LEDs on, keep it covered"; echo 1 > $G/gpio11/value; look dark+IR 4
echo ">> UNCOVER it"; sleep 2;                             look light+IR 3
echo 0 > $G/gpio11/value;                                  look light 2
echo "== done"
EOF
