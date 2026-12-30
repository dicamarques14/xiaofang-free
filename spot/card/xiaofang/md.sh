#!/bin/sh
# Motion notice. The image chip counts the blocks that changed (/proc/isp/md/0/counts, about 0 to 8 when still,
# up to 196 with a hand in front, measured 13/12/2026). Above the chosen level: one notice to MD_URL, then 60 s quiet.
# The camera has no HTTPS, so MD_URL is plain HTTP: an ntfy on the home network (the API accepts only http://).
# iSmartAlarm Spot: MD_SRC = pir (body heat sensor, GPIO 10, the default) | image | both. MD_SND=1 also plays a sound.
# Settings are read at the start: the page restarts this script when they change.
# Each detection also goes to /tmp/xf/md_seen (uptime) for recording by motion (rec.sh), with or without notice.
# Usage: md.sh (watch, started by start.sh) | md.sh test (one notice now)
CONF=${CONF:-$(cd "$(dirname "$0")" && pwd)/config.txt}
RUN=/tmp/xf
D=/proc/isp/md
get() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tr -d '\r' | head -n 1; }
log() { echo "$(TZ=UTC0 date '+%Y-%m-%d %H:%M:%S') $*" >> $RUN/log; }
up() { cut -d. -f1 /proc/uptime; }

get_url() { # get_url URL: busybox wget has no timeout option, so it is stopped after 10 s
  wget -q -O /dev/null "$1" 2>/dev/null & p=$!
  n=0; while kill -0 $p 2>/dev/null && [ $n -lt 10 ]; do sleep 1; n=$((n + 1)); done
  kill $p 2>/dev/null && { log "motion: notice timed out (${1%%\?*})"; return 1; }
  wait $p
}

notify() { # ntfy and/or a Home Assistant webhook (HA accepts GET once the webhook trigger allows it); ok if one went out
  r=1; ha=$(get MD_HA)
  [ -n "$ha" ] && get_url "$ha" && r=0
  url=$(get MD_URL); [ -n "$url" ] || return $r
  name=$(get HOSTNAME); name=${name:-xiaofang}
  case $(get MD_LANG) in pt) m="Movimento%20na%20c%C3%A2mera%20$name" ;; *) m="Motion%20on%20camera%20$name" ;; esac
  get_url "${url%/}/publish?message=$m&tags=rotating_light" && r=0   # ntfy publishes on GET to <topic>/publish
  return $r
}

if [ "$1" = test ]; then notify; exit $?; fi

src=$(get MD_SRC); case $src in image|both) ;; *) src=pir ;; esac
md=$(get MD); snd=$(get MD_SND)
case $(get MD_LEVEL) in high) min=5 ;; low) min=60 ;; *) min=20 ;; esac
PIR=/sys/class/gpio/gpio10
if [ $src != image ]; then
  [ -d $PIR ] || echo 10 > /sys/class/gpio/export
  echo in > $PIR/direction
  [ -r $PIR/value ] || { log "motion: no PIR"; [ $src = pir ] && exit 0; src=image; }
fi
if [ $src != pir ]; then
  [ -w $D/enable ] || { log "motion: no image detector"; [ $src = image ] && exit 0; src=pir; }
fi
trap 'echo 0 > $D/enable; exit 0' TERM INT
if [ $src = pir ]; then echo 0 > $D/enable; else echo 1 > $D/enable; fi 2>/dev/null
log "motion on ($src)"
start=$(( $(up) + 15 ))   # the image settles for a few seconds after start (exposure): not motion
[ $(up) -lt 60 ] && start=60
quiet=$start
while :; do   # shell builtins while nothing moves; a PIR pulse lasts 1 s or more
  why=
  if [ $src != image ]; then v=; read v < $PIR/value; [ "$v" = 1 ] && why=PIR; fi
  if [ -z "$why" ] && [ $src != pir ]; then
    n=; read n 2>/dev/null < $D/0/counts; case $n in ''|*[!0-9a-fA-Fx]*) n=0 ;; esac
    n=$((n)); [ $n -ge $min ] && why="$n blocks"
  fi
  if [ -n "$why" ]; then
    now=$(up)
    if [ $now -ge $start ]; then
      echo $now > $RUN/md_seen
      if [ "$md" = 1 ] && [ $now -ge $quiet ]; then
        TZ=UTC0 date '+%Y-%m-%d %H:%M' > $RUN/md_last
        [ "$snd" = 1 ] && sh "$(dirname "$0")/sound.sh" </dev/null >/dev/null 2>&1 &
        if notify; then log "motion: $why, notice sent"; else log "motion: $why"; fi
        quiet=$(( $(up) + 60 ))
      fi
    fi
  fi
  usleep 400000
done
