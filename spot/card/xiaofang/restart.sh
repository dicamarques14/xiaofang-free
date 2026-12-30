#!/bin/sh
# iSmartAlarm Spot: restarts the camera. The kernel's own reboot only halts this board ("Reboot failed -- System halted")
# until the watchdog acts, so the microcontroller is asked to do it (bin/spot/mcu, SIGUSR1). reboot stays as the way out.
RUN=/tmp/xf
# way out if a step below hangs (a failing card): without its feeder the watchdog resets the board
( sleep 40; for p in $(ps | grep '[m]cu\.sh' | sed 's/^ *\([0-9]*\).*/\1/') $(pidof mcu); do kill -9 $p; done ) </dev/null >/dev/null 2>&1 &
# lights off: a green one would say that the camera is connected
for p in $(ps | grep '[i]r-led.sh' | sed 's/^ *\([0-9]*\).*/\1/'); do kill $p; done 2>/dev/null
{ echo 0 > /sys/class/gpio/gpio6/value; gpio_led -n 3 -m 1 -v 0; } >/dev/null 2>&1
rm -f /etc/xiaofang/tries   # a restart on purpose is not a failed start (boot.sh)
sync
for p in $(ps | grep -E '[r]ec\.sh|[s]pot/video|[m]d\.sh' | sed 's/^ *\([0-9]*\).*/\1/'); do kill $p; done 2>/dev/null
sleep 2
for m in $(sed -n 's#^/dev/mmcblk[^ ]* \([^ ]*\) .*#\1#p' /proc/mounts); do umount "$m" || mount -o remount,ro "$m"; done 2>/dev/null
mount -o remount,ro /etc 2>/dev/null   # nothing is being written to the flash when the power goes
sync
p=; read p 2>/dev/null < $RUN/mcu.pid
[ -n "$p" ] && [ -d /proc/$p ] && kill -USR1 $p && sleep 8
reboot
