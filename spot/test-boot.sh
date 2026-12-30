#!/bin/bash
# PC only: runs flash/boot.sh with fake programs and redirected paths, and checks the order and rough timing. About 30 s.
#   bash test-boot.sh
# Times are seconds since boot.sh began (about 10.6 s after power on). The PC is much faster than the camera: only the
# waits are real here, not the time each program takes. start.sh: only the order of "all" and its waits are checked.
here=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); groups=
trap 'for g in $groups; do kill -9 -- -$g; done 2>/dev/null; rm -rf "${w:?}"' EXIT
now() { local u x; read -r u x < /proc/uptime; echo "${u/./}"; }   # hundredths of a second

mk() { # mk CASE CONFIG: its own folder; no card, video drivers loaded, udhcpc returns at once
  local d=$w/$1 c; mkdir -p "$d"/{bin,etc,run}
  sed -e "s#^export PATH=.*#export PATH=$d/bin:/usr/bin:/bin#" -e "s#^XF=.*#XF=$d/etc#" -e "s#^RUN=.*#RUN=$d/run#" -e "s#> */dev/console#>> $d/console#" \
    -e "s#/proc/partitions#$d/partitions#g" -e "s#/proc/net/dev#$d/netdev#g" -e "s#/dev/video2#$d/video2#g" -e "s#/sys/class/gpio#$d/gpio#g" -e "s#/dev/snd/pcmC0D0c#$d/pcm#g" -e "s#/etc/resolv.conf#$d/resolv#g" \
    -e "s#/var/run/#$d/#g" "$here/flash/boot.sh" > "$d/boot.sh"
  if sed -e 's/#.*//' -e "s#$d##g" "$d/boot.sh" | grep -oE '/(etc|dev|proc|var|tmp|sys|media)/[a-z0-9/]*' | grep -vxE '/dev/null|/proc/uptime'; then echo "FAIL  path not redirected"; exit 1; fi
  printf "$2" > "$d/etc/config.txt"; : > "$d/calls"; : > "$d/console"; : > "$d/mcu"; echo old > "$d/resolv"
  echo "31 0 768 mtdblock0" > "$d/partitions"; echo "wlan0: 0" > "$d/netdev"; echo "ar0130 1 0" > "$d/modules"; : > "$d/video2"; : > "$d/pcm"; mkdir "$d/gpio"; echo 99 > "$d/klogd"
  for c in wpa_supplicant udhcpc route hostname sync ifconfig; do
    printf '#!/bin/bash\nread -r u x < /proc/uptime; echo "$u %s $*" >> "%s/calls"\n' $c "$d" > "$d/bin/$c"; done
  echo '[ $# = 1 ] && echo "  inet addr:192.0.2.7  Bcast:x"; exit 0' >> "$d/bin/ifconfig"
  printf '#!/bin/bash\ncat "%s/modules"\n' "$d" > "$d/bin/lsmod"
  printf '#!/bin/bash\n[ "$1" = klogd ] && cat "%s/klogd" 2>/dev/null\n' "$d" > "$d/bin/pidof"
  printf 'read -r u x < /proc/uptime; echo "$u start $*" >> "%s/calls"\n' "$d" > "$d/etc/start.sh"
  printf 'read -r u x < /proc/uptime; echo "$u mcu" >> "%s/calls"\n' "$d" > "$d/etc/mcu.sh"
  chmod +x "$d"/bin/*
}
card() { echo "179 1 1000 mmcblk0p1" >> "$w/$1/partitions"; }
later() { ( sleep "$2"; eval "$3" ) & }   # later CASE SECONDS COMMAND, run with $d as the folder of the case
go() { now > "$w/$1/t0"; setsid bash --posix "$w/$1/boot.sh" run & groups="$groups $!"; }

S='WIFI_SSID=home\nWIFI_PASS=secret-pw\n'
mk nocard "${S}HOSTNAME=cam1\n"
mk takeover "$S"; card takeover
mk latecard "$S"
mk dead "$S"; card dead
mk late "$S"; : > "$w/late/modules"; rm "$w/late/video2"
mk never "$S"; : > "$w/never/modules"; rm "$w/never/video2"
mk noaudio "$S"; rm "$w/noaudio/pcm"
mk noklogd "$S"; rm "$w/noklogd/klogd"
mk nowifi ''
mk manual "${S}NET_MODE=manual\nNET_IP=192.0.2.9\nNET_MASK=255.255.255.0\nNET_GW=192.0.2.1\nNET_DNS=192.0.2.2\n"
mk hang "$S"; echo 'exec sleep 300' >> "$w/hang/bin/udhcpc"
for c in nocard takeover latecard dead late never noaudio noklogd nowifi manual hang; do go $c; done
later takeover 8 'touch "$w/takeover/run/booted"'
later latecard 3 'card latecard'
later latecard 14 'touch "$w/latecard/run/booted"'
later late 7 'echo "ar0130 1 0" > "$w/late/modules"'
later noaudio 8 ': > "$w/noaudio/pcm"'
later late 9 ': > "$w/late/video2"'

at() { # at CASE TEXT: when it first appears in the calls or on the console, in hundredths; nothing if never
  local t; t=$(sed -n "s/^XF //p" "$w/$1/console" | cat "$w/$1/calls" - | grep -F -- "$2" | head -n 1 | cut -d' ' -f1)
  [ -n "$t" ] && echo $((${t/./} - $(<"$w/$1/t0"))); }
between() { local t; t=$(at "$1" "$2"); [ -n "$t" ] && [ $t -ge $(($3 * 100)) ] && [ $t -le $(($4 * 100)) ]; }   # CASE TEXT FROM TO
order() { local c=$1 last=-1 t; shift; for x; do t=$(at $c "$x"); [ -n "$t" ] && [ $t -ge $last ] || return 1; last=$t; done; }
called() { grep -qF -- "$2" "$w/$1/calls"; }
exact() { cut -d' ' -f2- "$w/$1/calls" | grep -qxF -- "$2"; }
bad=0; count=0
t() { local c=$1 name=$2; shift 2; count=$((count + 1)); if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; bad=1; sed 's/^/        /' "$w/$c/calls" "$w/$c/console" 2>/dev/null; fi; }

# start.sh, while the cases above run
mkdir -p "$w/svc/bin" "$w/svc/run"; : > "$w/svc/calls"; : > "$w/svc/console"
sed "s#^RUN=.*#RUN=$w/svc/run#" "$here/card/xiaofang/start.sh" > "$w/svc/start.sh"; : > "$w/svc/config.txt"
printf '#!/bin/bash\ncat "%s/svc/pid" 2>/dev/null\n' "$w" > "$w/svc/bin/pidof"; printf '#!/bin/bash\n' > "$w/svc/bin/lsmod"; chmod +x "$w"/svc/bin/*
awk -v o="$w/svc/calls" '/^case "\$1" in/ { split("clock image osd lights web video ssh motion rec setupap button", f); for (i in f) print f[i] "() { echo " f[i] " >> " o "; }" } { print }' "$w/svc/start.sh" > "$w/svc/order.sh"
svc() { local a; a=$(now); PATH=$w/svc/bin:$PATH bash --posix "$w/svc/start.sh" $1 >/dev/null 2>&1; took=$(($(now) - a)); }   # no password set: it stops after the stop step
c() { bash --posix "$w/svc/order.sh" all && [ "$(tr '\n' ' ' < "$w/svc/calls")" = "clock image osd lights web video ssh motion rec setupap button " ]; }; t svc "start.sh all: page, then video, then SSH, setup network and button last" c
c() { svc video; [ $took -lt 80 ] && svc ssh && [ $took -lt 80 ]; }; t svc "start.sh: no wait when nothing was running" c
c() { local p; sleep 300 & p=$!; disown $p; echo $p > "$w/svc/pid"; svc video; [ $took -ge 100 ] && ! kill -0 $p 2>/dev/null; }; t svc "start.sh: stops a running program and waits 1 s" c

for n in $(seq 330); do # until every case has ended its start
  left=; for c in nocard takeover latecard dead late never noaudio noklogd nowifi manual hang; do grep -qE 'services started|taken over' "$w/$c/console" || left=1; done
  [ -z "$left" ] && break; sleep 0.1
done
sleep 0.5

c() { [ "$(<"$w/nocard/gpio/export")" = 6 ]; }; t nocard "green light off at the start" c
c() { between nocard 'start all' 5 7 && order nocard 'start lights' wpa_supplicant 'udhcpc -i' 'start all' 'services started' 'address 192.0.2.7'; }; t nocard "no card: services after 5 s, in order, then the address" c
c() { exact nocard "udhcpc -i wlan0 -b -t 5 -T 2 -A 3 -p $w/nocard/udhcpc.pid -x hostname:cam1" && exact hang "udhcpc -i wlan0 -b -t 5 -T 2 -A 3 -p $w/hang/udhcpc.pid"; }; t nocard "udhcpc options, with and without a name" c
c() { local x; for x in nocard takeover latecard dead late never noaudio noklogd nowifi manual hang; do between $x mcu 0 1 || return 1; done; }; t nocard "microcontroller first in every case" c
c() { between takeover 'taken over' 8 10 && ! called takeover start && ! called takeover wpa_supplicant && ! called takeover ifconfig; }; t takeover "card takes over at 8 s: nothing else is started" c
c() { between latecard 'taken over' 14 16 && ! called latecard start && ! called latecard wpa_supplicant; }; t latecard "card seen only at 3 s, takes over at 14 s: it still wins" c
c() { between dead 'start all' 25 28; }; t dead "card whose script never takes over: services after 25 s" c
c() { between late 'start all' 9 11 && ! grep -q 'not ready' "$w/late/console"; }; t late "video drivers 9 s late: services wait for both" c
c() { between never 'start all' 20 23 && grep -q 'video or audio drivers not ready' "$w/never/console"; }; t never "video drivers never: services after 15 s more, and it says so" c
c() { between noaudio 'start all' 8 10; }; t noaudio "audio driver 8 s late: services wait for it" c
c() { between noklogd 'start all' 25 28; }; t noklogd "no klogd yet: the old 25 s" c
c() { between nowifi 'start all' 5 7 && [ -f "$w/nowifi/run/nowifi" ] && ! called nowifi wpa_supplicant && ! called nowifi udhcpc; }; t nowifi "no Wi-Fi set: services all the same" c
c() { between manual 'start all' 5 7 && exact manual 'ifconfig wlan0 192.0.2.9 netmask 255.255.255.0 up' && exact manual 'route add default gw 192.0.2.1 wlan0' && ! called manual udhcpc && [ "$(<"$w/manual/resolv")" = 'nameserver 192.0.2.2' ]; }; t manual "fixed address: set, no udhcpc" c
c() { between hang 'start all' 5 7; }; t hang "udhcpc that never returns does not hold up the services" c
c() { ! cat "$w"/*/console "$w"/*/run/log | grep -q 'home\|secret-pw'; }; t nocard "no Wi-Fi details on the serial port or in the log" c

[ $bad = 0 ] && echo "PASS: $count checks" || echo "FAILED"
exit $bad
