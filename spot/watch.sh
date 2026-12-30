#!/usr/bin/env bash
# Run from the PC: records the camera's state every 2 s until it restarts, to find why. Only reads; writes nothing to the flash.
#   bash watch.sh CAMERA_ADDRESS [minutes]      default 30 minutes; Ctrl-C stops it
# Each line: uptime, free memory (KB), load, gain, exposure and scene light, ir and amp pins, mcu = watchdog feeder running, wifi signal.
set -uo pipefail
ip=${1:?give the camera address}; min=${2:-30}
here=$(cd "$(dirname "$0")" && pwd); log=$here/logs/watch-$(date +%m%d-%H%M%S).log
mkdir -p "$here/logs"; echo "recording to $log"
ssh -o ServerAliveInterval=3 -o ServerAliveCountMax=3 "root@$ip" "END=$((min * 60)) sh -s" <<'EOF' | while IFS= read -r l; do echo "$(date +%T) $l"; done | tee "$log"
rd() { r=; read r 2>/dev/null < $1; }
rd /proc/uptime; s=${r%%.*}; t=$s
echo "start: up $s s, kernel messages about memory or crashes: $(dmesg | grep -icE 'out of memory|oom|oops|panic|allocation failure')"
dmesg | grep -iE 'out of memory|oom|oops|panic|allocation failure' | tail -n 5
grep -E 'night vision|motion on|clock synced' /tmp/xf/log 2>/dev/null | tail -n 8
while [ $((t - s)) -lt $END ]; do
  rd /proc/uptime; t=${r%%.*}
  f=0; while read k v x; do case $k in MemFree:|Buffers:|Cached:) f=$((f + v)) ;; esac; done < /proc/meminfo
  rd /proc/loadavg; load=${r%% *}
  rd /proc/isp/ae/gain; g=$r; rd /proc/isp/ae/exp_time; e=$r; rd /proc/isp/ae/absy; y=$r
  rd /tmp/xf/light; li=$r
  rd /sys/class/gpio/gpio11/value; ir=$r
  rd /sys/class/gpio/gpio5/value; amp=$r
  mcu=no; ps | grep -q '[m]cu.sh' && mcu=yes
  sig=; while read k st q lv x; do [ "$k" = wlan0: ] && sig=$lv; done < /proc/net/wireless
  echo "up=$t mem=$f load=$load gain=$g exp=$e absy=$y light=$li ir=$ir amp=$amp mcu=$mcu wifi=$sig"
  sleep 2
done 2>/dev/null
echo "end: no restart"
EOF
if grep -q 'end: no restart' "$log"; then echo "== stayed up"; else echo "== connection lost at $(date +%T): restart, or Wi-Fi dropped. Last lines are in $log"; fi
