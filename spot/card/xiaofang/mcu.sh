#!/bin/sh
# iSmartAlarm Spot: keeps the microcontroller on /dev/ttyS1 from resetting the camera (it is the watchdog).
# bin/spot/mcu proves itself the way the stock app does, then feeds it every 10 s; see spot/src/mcu.c.
# Without that program: only the feed, FE 02 2A 0B B8 ED. That is enough after the stock app has run (card start),
# but not when starting from flash: the camera then restarts every 5 minutes.
XF=$(cd "$(dirname "$0")" && pwd)
PORT=/dev/ttyS1
if [ -x $XF/bin/spot/mcu ]; then
  # kept open: start.sh ssh may cover /root later, and a program started again must still find the stock app
  A=/root/etc_default/iSC3S/iSC3S
  [ -r $A ] && exec 4< $A && A=/proc/self/fd/4
  quick=0
  while [ $quick -lt 5 ]; do   # one that cannot run at all gives way to the plain feed below
    read t0 x < /proc/uptime
    $XF/bin/spot/mcu $PORT $A 2> /dev/console
    echo "XF mcu: ended, code $?, starting again" > /dev/console   # 10 to 15: it was stuck, see where in mcu.c
    read t1 x < /proc/uptime
    if [ $((${t1%.*} - ${t0%.*})) -lt 5 ]; then quick=$((quick + 1)); else quick=0; fi
    sleep 2
  done
fi
busybox stty -F $PORT 57600 raw -echo cs8 -parenb -cstopb clocal cread 2>/dev/null || echo "XF mcu: stty failed" > /dev/console
exec 3<>$PORT || { echo "XF mcu: cannot open $PORT" > /dev/console; exit 1; }
first=1
while :; do
  if printf '\376\002\052\013\270\355' >&3; then
    [ -n "$first" ] && echo "XF mcu: feeding" > /dev/console; first=
  else
    echo "XF mcu: write failed" > /dev/console
  fi
  sleep 10
done
