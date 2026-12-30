#!/bin/sh
# iSmartAlarm Spot: the camera's own open Wi-Fi network, "spot-setup", to choose the Wi-Fi on http://192.168.4.1
#   setup-ap.sh watch   started with the services: opens it when no Wi-Fi is set or none is joined within 3.5 minutes
#   setup-ap.sh now     the button on the page
#   setup-ap.sh leave   the page's Restart while the network is open
# $RUN/ap exists while the network is open (or opening). The only way out is a restart of the camera.
# The wl way worked on the camera (2026-12-30), the dhd_helper way was never needed. Each step leaves its exit code in $RUN/log. Never log names of other networks or passwords.
XF=$(cd "$(dirname "$0")" && pwd)
CONF=${CONF:-$XF/config.txt}
RUN=${XF_TEST_RUN:-/tmp/xf}; mkdir -p $RUN
UPTIME=${XF_TEST_UPTIME:-/proc/uptime}; NETDEV=${XF_TEST_NETDEV:-/proc/net/dev}   # the test names are only for test-setup-ap.sh on the PC
export PATH=$PATH:/bin:/sbin:/usr/bin:/usr/sbin
NAME=spot-setup; IP=192.168.4.1
JOIN=210; IDLE=600; HARD=1800   # seconds
CR=$(printf '\r')
get() { # the shell's own read: each program started costs about 60 ms on this camera
  [ -f "$CONF" ] || return 0
  while IFS= read -r l || [ -n "$l" ]; do case $l in "$1="*) l=${l#*=}; printf '%s\n' "${l%"$CR"}"; return ;; esac; done < "$CONF"
}
CONSOLE=${XF_TEST_UPTIME:+/dev/null}   # not from the test on the PC
log() { # also on the serial port: the log is in memory, and leaving the network is a restart
  echo "$(TZ=UTC0 date '+%Y-%m-%d %H:%M:%S') setup network: $*" >> $RUN/log
  { echo "XF setup network: $*" > ${CONSOLE:-/dev/console}; } 2>/dev/null
}
up() { read u rest < $UPTIME; u=${u%%.*}; }   # sets $u; steady while the wall clock jumps
ssid_set() { [ -n "$(get WIFI_SSID)" ]; }

run() { # output in $RUN/ap.out; a command that hangs is stopped after about 10 s
  "$@" > $RUN/ap.out 2>&1 &
  pid=$!; n=0
  while kill -0 $pid 2>/dev/null; do
    n=$((n + 1)); [ $n -gt 50 ] && { kill -9 $pid; return 124; }
    usleep 200000 2>/dev/null || sleep 1
  done
  wait $pid
}
step() { run "$@"; r=$?; log "$*: $r"; return $r; }

# a fixed address is there before Wi-Fi joins: also require the access point
joined() { iwconfig wlan0 2>/dev/null | grep 'Access Point: [0-9A-Fa-f][0-9A-Fa-f]:' | grep -qv '00:00:00:00:00:00' && ifconfig wlan0 2>/dev/null | grep -q 'inet addr'; }
join() { # join SECONDS: true once joined for 4 checks in a row, false after the limit
  up; t0=$u; held=0
  while :; do
    if joined; then held=$((held + 1)); [ $held -ge 4 ] && return 0
    else held=0; up; [ $((u - t0)) -ge $1 ] && return 1; fi
    sleep 5
  done
}

je() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/[[:cntrl:]]//g' | tr -d '\n'; }
scan() { # kept for the page, in the form its scan answers: the chip cannot look for networks while it is one
  k=0; until run iwlist wlan0 scan && grep -q ' Cell ' $RUN/ap.out; do k=$((k + 1)); [ $k -ge 3 ] && break; sleep 2; done
  log "$(grep -c ' Cell ' $RUN/ap.out) networks found"
  { sed -n 's/.* Cell .*/C/p; s/.*Quality[=:]\([0-9]*\)\/\([0-9]*\).*/Q \1 \2/p; s/.*ESSID:"\(.*\)"/E \1/p' $RUN/ap.out; echo C; } | { first=1; name=; q=0
    printf '{"nets":['
    while read tag rest; do
      case $tag in
        E) name=$rest ;;
        Q) set -- $rest; [ "${2:-0}" -gt 0 ] && q=$(($1 * 100 / $2)) ;;
        C) if [ -n "$name" ]; then [ $first = 1 ] || printf ','; first=0; printf '{"ssid":"%s","signal":%s}' "$(je "$name")" "$q"; fi; name=; q=0 ;;
      esac
    done
    printf ']}\n'; } > $RUN/scan.new && mv $RUN/scan.new $RUN/scan
}

is_ap() { step wl ap; v=; read v rest < $RUN/ap.out; [ "$v" = 1 ]; }
way1() {
  step wl ssid ""; step wl mpc 0; step wl down; step wl ap 1; step wl nmode 1; step wl gmode auto; step wl up
  step wl channel 6; step wl auth 0; step wl wpa_auth 0; step wl wsec 0; step wl maxassoc 4; step wl closed 0
  step wl ssid $NAME && is_ap
}
undo() { step wl down; step wl ap 0; step wl up; }
way2() { step dhd_helper iface wlan0 ssid $NAME hidden n bgnmode bgn chan 6 amode open emode none || is_ap; }

open_ap() { # 0 open, 1 the chip refused (client Wi-Fi is stopped), 2 nothing was changed
  mkdir $RUN/ap 2>/dev/null || { log "already open"; return 2; }
  k=0; until grep -q 'wlan0:' $NETDEV; do k=$((k + 1)); [ $k -gt 60 ] && { rmdir $RUN/ap; log "no wlan0, not opened"; return 2; }; sleep 1; done
  log "opening"
  ifconfig wlan0 up; scan
  for p in $(pidof wpa_supplicant udhcpc); do kill $p; done; sleep 1
  ifconfig wlan0 0.0.0.0 up; route del default 2>/dev/null
  way1 || { undo; way2; } || { undo; rmdir $RUN/ap; log "could not open"; return 1; }
  step ifconfig wlan0 $IP netmask 255.255.255.0 up
  : > $RUN/udhcpd.leases
  # router and dns: Android drops a network that gives neither
  printf '%s\n' "start 192.168.4.20" "end 192.168.4.60" "interface wlan0" "lease_file $RUN/udhcpd.leases" "pidfile $RUN/udhcpd.pid" \
    "option subnet 255.255.255.0" "option router $IP" "option dns $IP" "option lease 3600" > $RUN/udhcpd.conf
  step udhcpd $RUN/udhcpd.conf
  log "open, page at http://$IP"
}

client() { # normal Wi-Fi again, as boot.sh started it
  log "back to the normal Wi-Fi"
  ifconfig wlan0 up
  wpa_supplicant -B -i wlan0 -c $RUN/wpa.conf >/dev/null 2>&1
  if [ "$(get NET_MODE)" = manual ] && [ -n "$(get NET_IP)" ]; then
    ifconfig wlan0 "$(get NET_IP)" netmask "$(get NET_MASK)" up
    gw=$(get NET_GW); [ -n "$gw" ] && route add default gw "$gw" wlan0
  else udhcpc -i wlan0 -b -t 5 -T 2 -A 3 -p /var/run/udhcpc.pid >/dev/null 2>&1; fi
}

leave() { # boot.sh confirms a start 180 s after its own beginning and removes "tries"; three shorter starts bring the stock app
  log "$1, restarting"
  while up; [ $u -lt 180 ] || { [ -f $XF/tries ] && [ $u -lt 300 ]; }; do sleep 5; done
  sh $XF/restart.sh
  exit 0
}

clients() { run wl assoclist; while read a b; do case "$a $b" in *??:??:??:??:??:??*) return 0 ;; esac; done < $RUN/ap.out; return 1; }
hold() { # while the network is open
  up; t0=$u; seen=$u
  while :; do
    sleep 10; up
    ssid_set || { t0=$u; seen=$u; continue; }   # nowhere else to go: no limit. Once saved on the page, the limits count from there.
    clients && seen=$u
    [ $((u - seen)) -ge $IDLE ] && leave "nobody connected"
    [ $((u - t0)) -ge $HARD ] && leave "open for long enough"
  done
}

case "$1" in
  watch)
    ssid_set && join $JOIN && { log "not needed"; exit 0; }
    open_ap; case $? in 0) hold ;; 2) exit 0 ;; esac
    ssid_set || exit 1
    client; join $HARD || leave "no Wi-Fi" ;;
  now)
    sleep 2   # the page gets its answer first
    open_ap; case $? in 0) hold ;; 1) leave "back to the normal Wi-Fi" ;; esac ;;
  leave) sleep 2; leave "asked on the page" ;;
  *) echo "usage: setup-ap.sh watch | now | leave"; exit 2 ;;
esac
