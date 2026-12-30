#!/usr/bin/env bash
# Run from the PC: which pin is the reset button? Shows every input pin that changes, for 40 s, over SSH.
#   bash test-button.sh <camera address>
# It only reads pins that are already there: nothing is exported, written or left on the camera.
set -euo pipefail
[ $# = 1 ] && [[ $1 =~ ^[A-Za-z0-9.:-]+$ && $1 != -* ]] || { echo "usage: bash test-button.sh <camera address>"; exit 2; }
echo "When the list has been shown, press the button for about 2 s, let go, wait 3 s. Do it 3 times."
ssh "root@$1" 'sh -s' <<'EOF2'
G=${G:-/sys/class/gpio}; SECS=${SECS:-40}
up() { read u rest < /proc/uptime; f=${u#*.}; u=${u%%.*}${f%?}; }   # tenths of a second, without starting a program
list=
for d in $G/gpio[0-9]*; do
  n=${d##*/gpio}; case $n in ''|*[!0-9]*) continue ;; esac   # not gpiochip
  dir=; v=; read dir 2>/dev/null < $d/direction; read v 2>/dev/null < $d/value
  case $n in 2) w="  (the likely button)" ;; 10) w="  (motion sensor, changes by itself)" ;; 18) w="  (light sensor, may change by itself)" ;; *) w= ;; esac
  echo "GPIO $n: ${dir:-direction unknown}, ${v:-cannot be read}$w"
  [ "$dir" = out ] && [ $n != 2 ] && continue   # lights and amplifier; pin 2 is watched in any case
  [ -n "$v" ] && { list="$list $n"; eval "o$n=\$v c$n=0"; }
done
[ -n "$list" ] || { echo "no input pins to watch"; exit 1; }
echo "== watching$list for $SECS s: press now"
up; t0=$u; e=0
while [ $e -lt $((SECS * 10)) ]; do
  for n in $list; do
    v=; read v 2>/dev/null < $G/gpio$n/value; eval "o=\$o$n"
    [ -n "$v" ] && [ "$v" != "$o" ] || continue
    up; e=$((u - t0)); echo "$((e / 10)).$((e % 10)) s  GPIO $n: $o to $v"
    eval "o$n=\$v c$n=\$((c$n + 1))"
  done
  usleep 100000 2>/dev/null || sleep 1
  up; e=$((u - t0))
done
echo "== done"
for n in $list; do eval "c=\$c$n o=\$o$n"; [ $c = 0 ] || echo "GPIO $n changed $c times, now $o"; done
EOF2
