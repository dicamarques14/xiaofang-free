#!/bin/sh
# iSmartAlarm Spot: the reset button. The action comes on release and is the one the light was showing:
#   under 5 s nothing | 5 to 15 s setup network (setup-ap.sh) | 17 to 30 s our settings are reset, then a restart | over 30 s nothing
#   button.sh watch    started with the services
#   button.sh finish   start.sh, when a reset was cut off by the power
# The pin is only read. If it is missing, an output, or already low at the start, nothing happens until it has been seen released.
PIN=2   # 0 = pressed. Confirmed on the camera with test-button.sh, 2026-12-30
XF=$(cd "$(dirname "$0")" && pwd)
CONF=${CONF:-$XF/config.txt}
RUN=${XF_TEST_RUN:-/tmp/xf}; mkdir -p $RUN
P=${XF_TEST_GPIO:-/sys/class/gpio}/gpio$PIN; UPTIME=${XF_TEST_UPTIME:-/proc/uptime}   # the test names are only for test-button-sim.sh on the PC
MARK='# settings reset with the button'   # never an empty file: boot.sh would start the stock app
log() { echo "$(TZ=UTC0 date '+%Y-%m-%d %H:%M:%S') button: $*" >> $RUN/log; }
up() { read u rest < $UPTIME; f=${u#*.}; u=${u%%.*}${f%?}; }   # sets $u, in tenths of a second
nap() { usleep 200000 2>/dev/null || sleep 1; }

pin() { # sets $s: down, up, or empty when it cannot be read. Only a real number other than 0 counts as released
  v=; read v 2>/dev/null < $P/value
  case $v in 0) s=down ;; ''|*[!0-9]*) s= ;; *) s=up ;; esac
}
zone() { # ir-led.sh shows it: ap = red and green in turns, reset = fast red, empty = normal light
  [ "$1" = "$z" ] && return
  z=$1
  if [ -n "$z" ]; then echo $z > $RUN/button; else rm -f "${RUN:?}/button"; fi
}

# A reset cut off at any point leaves either the old settings, or $CONF.reset, and then the next start finishes the job.
finish() { # the login tokens and keys go before the settings change place: none can outlive the old password
  [ -s "$CONF.reset" ] || return 1
  # .new.*: left by a save on the page that was cut off, may hold the old Wi-Fi password
  rm -f "${XF:?}/sessions" "${XF:?}/sessions.new" "${XF:?}/ssh/authorized_keys" "${CONF:?}".new.* && sync &&
    mv "$CONF.reset" "$CONF" && sync && log "settings reset"
}
reset() {
  # the lock of put in the page's api: a save going on now would bring the old settings back
  n=0; until mkdir $RUN/conf.lock 2>/dev/null; do n=$((n + 1)); [ $n -ge 25 ] && break; nap; done
  new=$CONF.reset.new; l=
  { echo "$MARK" > "$new" && chmod 600 "$new" && sync; } 2>/dev/null
  [ -w /proc/sys/vm/drop_caches ] && echo 3 > /proc/sys/vm/drop_caches   # so the check reads the flash, not the memory
  read -r l 2>/dev/null < "$new"
  if [ "$l" != "$MARK" ] || ! mv "$new" "$CONF.reset"; then
    rm -f "${new:?}" "${CONF:?}.reset"; rmdir $RUN/conf.lock 2>/dev/null
    log "reset failed, settings kept"; return 1
  fi
  sync
  for p in $(pidof boa api); do kill -9 $p; done   # the page: nobody creates a user or saves in the seconds before the restart
  finish || log "reset not finished, the next start goes on with it"
  ( sh $XF/sound.sh; sh $XF/sound.sh ) </dev/null >/dev/null 2>&1 &
  p=$!; n=0; while kill -0 $p 2>/dev/null && [ $n -lt 30 ]; do n=$((n + 1)); nap; done   # a sound that hangs does not stop the restart
  sh $XF/restart.sh
}

released() {
  a=$z; zone ''; t0=
  case $a in
    ap) [ -d $RUN/ap ] && { log "setup network already open"; return; }
      log "setup network"
      ( sh $XF/sound.sh </dev/null >/dev/null 2>&1 & )
      ( CONF=$CONF sh $XF/setup-ap.sh now </dev/null >/dev/null 2>&1 & ) ;;
    reset) # the light needs up to 1.5 s to show it: let go before 17 s, nothing happens
      [ $e -ge 170 ] || { log "let go between 15 and 17 s, nothing done"; return; }
      log "reset"; zone reset; reset; zone '' ;;   # red until restart.sh switches the light off
  esac
}

watch() {
  rm -f "${RUN:?}/button"; z=
  pin; d=; read d 2>/dev/null < $P/direction
  [ -n "$s" ] && [ "$d" != out ] || { log "off: pin $PIN is missing or not an input"; return 1; }
  trap 'rm -f "${RUN:?}/button"' EXIT; trap 'exit 0' HUP INT TERM
  armed=; ups=0; t0=
  while :; do
    pin
    case $s in
      down) ups=0
        if [ -n "$armed" ]; then
          up; t0=${t0:-$u}; e=$((u - t0))
          if [ $e -gt 300 ]; then zone ''; t0=; armed=; log "held too long, ignored until released"
          elif [ $e -ge 150 ]; then zone reset
          elif [ $e -ge 50 ]; then zone ap; fi
        fi ;;
      up) ups=$((ups + 1))   # twice in a row: a bounce is not a release
        if [ $ups -ge 2 ]; then [ -z "$t0" ] || released; armed=1; fi ;;
      *) ups=0; armed=; t0=; zone '' ;;
    esac
    if [ -n "$t0" ]; then nap; else sleep 1; fi
  done
}

case "$1" in
  watch|finish) $1 ;;
  *) echo "usage: button.sh watch | finish"; exit 2 ;;
esac
