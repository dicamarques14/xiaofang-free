#!/bin/sh
# iSmartAlarm Spot: xiaofang-free started from the camera's own flash (/etc/xiaofang), without the stock app.
#   boot.sh check   called by /etc/init.d/rcS: exit 0 = start ours, anything else = start the stock app
#   boot.sh run     brings everything up
# Ways back to the stock app: three starts in a row that do not last 3 minutes (stock for one start, then ours again), or the file /etc/xiaofang/off.
# A card with snx_autorun.sh wins if it is seen within about 16 s of power on (normally 8 s), so a bad install can be repaired from a card.
XF=/etc/xiaofang
CONF=$XF/config.txt
RUN=/tmp/xf
export PATH=/bin:/sbin:/usr/bin:/usr/sbin

say() { echo "XF $(cut -d' ' -f1 /proc/uptime) $*" > /dev/console; }   # never print Wi-Fi details here

check() {
  [ -f $XF/off ] && { say "flash: switched off, stock app"; return 1; }
  [ -s $CONF ] && [ -x $XF/bin/spot/video ] && [ -f $XF/mcu.sh ] && [ -f $XF/start.sh ] || { say "flash: files missing, stock app"; return 1; }
  n=$(cat $XF/tries 2>/dev/null); case $n in [0-9]) ;; *) n=0 ;; esac
  [ $n -ge 3 ] && { rm -f $XF/tries; sync; say "flash: 3 starts failed, stock app this time"; return 1; }
  echo $((n + 1)) > $XF/tries && sync
  return 0
}

run() {
  mkdir -p $RUN
  log() { echo "$(TZ=UTC0 date '+%Y-%m-%d %H:%M:%S') $*" >> $RUN/log; }   # in memory, to spare the flash
  get() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tr -d '\r' | head -n 1; }
  say "flash: boot"
  ( sh $XF/mcu.sh </dev/null >/dev/null 2>&1 & )   # first of all: the microcontroller resets a camera that stays silent
  ( sleep 180; rm -f $XF/tries; sync; say "flash: start confirmed" ) &

  # green light off: a restart may leave it on. ir-led.sh takes over after the wait for a card
  { [ -d /sys/class/gpio/gpio6 ] || echo 6 > /sys/class/gpio/export; echo out > /sys/class/gpio/gpio6/direction; } 2>/dev/null

  # a card is mounted about 8 s after power on; its own snx_autorun.sh then sets $RUN/booted. With no card in the slot
  # 5 s are enough (this starts at about 10.6 s); with one, wait all 25 s: it is the way to repair a bad install
  # klogd must be up too: a card start that ran while it was starting crashed the kernel once
  n=0
  while [ $n -lt 25 ] && [ ! -f $RUN/booted ]; do
    [ $n -ge 5 ] && [ -n "$(pidof klogd)" ] && ! grep -q mmcblk /proc/partitions && break
    n=$((n + 1)); sleep 1
  done
  [ -f $RUN/booted ] && { say "flash: a card has taken over"; exit 0; }
  touch $RUN/booted
  log "xiaofang-free boot from flash"

  ifconfig lo 127.0.0.1 netmask 255.0.0.0 up
  sh $XF/start.sh lights
  ssid=$(get WIFI_SSID); pass=$(get WIFI_PASS); name=$(get HOSTNAME)
  [ -n "$name" ] && hostname "$name"
  if [ -n "$ssid" ]; then
    n=0; while [ $n -lt 30 ] && ! grep -q 'wlan0:' /proc/net/dev; do n=$((n + 1)); sleep 1; done
    if printf '%s' "$pass" | grep -Eq '^[0-9a-f]{64}$'; then   # already hashed by wpa_passphrase
      printf 'network={\n\tssid="%s"\n\tscan_ssid=1\n\tpsk=%s\n}\n' "$ssid" "$pass"
    elif [ -n "$pass" ]; then
      printf 'network={\n\tssid="%s"\n\tscan_ssid=1\n\tpsk="%s"\n}\n' "$ssid" "$pass"
    else
      printf 'network={\n\tssid="%s"\n\tscan_ssid=1\n\tkey_mgmt=NONE\n}\n' "$ssid"
    fi > $RUN/wpa.conf
    chmod 600 $RUN/wpa.conf
    touch $RUN/wifi
    # the driver starts with a generic address; the stock app sets the camera's own one, so we must do it here
    mac=$(cat $XF/mac 2>/dev/null)
    [ -n "$mac" ] && { ifconfig wlan0 down; ifconfig wlan0 hw ether "$mac" || say "flash: address not set"; }
    ifconfig wlan0 up
    wpa_supplicant -B -i wlan0 -c $RUN/wpa.conf >/dev/null 2>&1
    if [ "$(get NET_MODE)" = manual ] && [ -n "$(get NET_IP)" ]; then
      ifconfig wlan0 "$(get NET_IP)" netmask "$(get NET_MASK)" up
      gw=$(get NET_GW); [ -n "$gw" ] && route add default gw "$gw" wlan0
      dns=$(get NET_DNS); [ -n "$dns" ] && [ "$(cat /etc/resolv.conf)" != "nameserver $dns" ] && echo "nameserver $dns" > /etc/resolv.conf
    else
      # on its own: it only leaves the foreground after its first round of questions, and Wi-Fi has not joined yet.
      # Short pauses: the usual 20 s between rounds (-A) delayed the address
      ( udhcpc -i wlan0 -b -t 5 -T 2 -A 3 -p /var/run/udhcpc.pid ${name:+-x hostname:$name} </dev/null >/dev/null 2>&1 & )
    fi
    log "wifi started"
  else
    touch $RUN/nowifi; log "no Wi-Fi set"
  fi
  # rcS loads the video and audio drivers in the background: start.sh picks the video program by ar0130, which opens the sound once
  n=0; until { lsmod | grep -q '^ar0130' && [ -e /dev/video2 ] && [ -e /dev/snd/pcmC0D0c ]; } || [ $n -ge 15 ]; do n=$((n + 1)); sleep 1; done
  [ $n -ge 15 ] && say "flash: video or audio drivers not ready after 15 s"
  say "flash: Wi-Fi started, starting services"
  sh $XF/start.sh all
  say "flash: services started"
  n=0; a=
  while [ $n -lt 60 ] && [ -z "$a" ]; do a=$(ifconfig wlan0 | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p'); n=$((n + 1)); sleep 1; done
  say "flash: address ${a:-none}"
}

case "$1" in
  check) check ;;
  run) run </dev/null >/dev/null 2>&1 ;;
  *) echo "usage: boot.sh check | run"; exit 2 ;;
esac
