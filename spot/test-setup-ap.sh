#!/bin/bash
# PC only: simulates setup-ap.sh, and the api's answers while the setup network is open, with fake programs and a fake clock.
#   bash test-setup-ap.sh
# Each fake sleep moves the fake uptime forward, so the real limits (3, 10 and 30 minutes) run in seconds.
# It proves the decisions only: whether the camera's chip accepts these commands can only be seen on the camera.
here=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); dummy=
trap '[ -n "$dummy" ] && kill $dummy 2>/dev/null; rm -rf "${w:?}"' EXIT
mkdir -p "$w/bin" "$w/xf/www/cgi-bin"; export W=$w
cp "$here/card/xiaofang/setup-ap.sh" "$w/xf/"
sed -e "s#^RUN=.*#RUN=$w/run#" -e "s#^export PATH=.*#export PATH=$w/bin:/usr/bin:/bin#" "$here/card/xiaofang/www/cgi-bin/api" > "$w/xf/www/cgi-bin/api"
fake() { { echo '#!/bin/bash'; cat; } > "$w/bin/$1"; chmod +x "$w/bin/$1"; }
# the clock; a script still running at the time in $w/end is stopped by its own sleep
fake sleep <<'F'
read u x < "$W/uptime"; u=$((${u%.*} + ${1%.*})); echo "$u.00 0" > "$W/uptime"
[ -f "$W/confirm" ] && [ $u -ge "$(<"$W/confirm")" ] && rm -f "$W/xf/tries"
[ -f "$W/save" ] && [ $u -ge "$(<"$W/save")" ] && echo WIFI_SSID=new >> "$W/xf/config.txt" && rm "$W/save"
[ $u -ge "$(<"$W/end")" ] && kill $PPID
exit 0
F
fake usleep <<<'exec /usr/bin/sleep 0.005'
fake wl <<'F'
echo "wl $*" >> "$W/calls"
[ -f "$W/hang" ] && [ "$1" = nmode ] && exec /usr/bin/sleep 20
case "$1 $2" in "ap ") if [ -f "$W/wl-bad" ]; then echo 0; else echo 1; fi ;;
  "assoclist ") read u x < "$W/uptime"; [ -f "$W/client" ] && [ ${u%.*} -lt "$(<"$W/client")" ] && echo "assoclist 02:00:00:00:00:09" ;; esac
exit 0
F
fake dhd_helper <<<'echo "dhd_helper $*" >> "$W/calls"; [ ! -f "$W/dhd-bad" ]'
fake ifconfig <<<'echo "ifconfig $*" >> "$W/calls"; [ $# = 1 ] && [ -f "$W/addr" ] && echo "  inet addr:192.0.2.7  Bcast:x"; exit 0'
fake iwconfig <<<'read u x < "$W/uptime"; if [ -f "$W/joins" ] && [ ${u%.*} -ge "$(<"$W/joins")" ]; then echo "  Access Point: 02:00:00:00:00:01"; else echo "  Access Point: Not-Associated"; fi'
fake iwlist <<'F'
printf '  Cell 01 - Address: 02:00:00:00:00:01\n  ESSID:"neighbour"\n  Quality=35/70  Signal\n  Cell 02 - Address: 02:00:00:00:00:02\n  ESSID:"a\\b c"\n  Quality:70/70\n'
F
fake pidof <<<'case " $* " in *" wpa_supplicant "*) cat "$W/pid" ;; esac'
for c in route udhcpd udhcpc wpa_supplicant hostname; do fake $c <<<"echo \"$c \$*\" >> \"\$W/calls\""; done
cat > "$w/xf/restart.sh" <<'F'
read u x < "$W/uptime"; echo "${u%.*}" >> "$W/restarted"
F

export XF_TEST_RUN=$w/run XF_TEST_UPTIME=$w/uptime XF_TEST_NETDEV=$w/netdev
fresh() { # fresh UPTIME END CONFIG
  rm -rf "$w/run"; rm -f "$w"/{hang,wl-bad,dhd-bad,client,joins,addr,save,confirm,calls,restarted} "$w/xf/tries"
  mkdir "$w/run"; : > "$w/calls"; echo "$1.00 0" > "$w/uptime"; echo "$2" > "$w/end"; echo "wlan0: 0" > "$w/netdev"; printf "$3" > "$w/xf/config.txt"
  [ -n "$dummy" ] && kill $dummy 2>/dev/null; /usr/bin/sleep 300 & dummy=$!; disown $dummy; echo $dummy > "$w/pid"; }
go() { { PATH=$w/bin:$PATH timeout 30 bash --posix "$w/xf/setup-ap.sh" "$1" > "$w/out" 2>&1; } 2>/dev/null; }
opened() { grep -q 'open, page at' "$w/run/log" 2>/dev/null; }
called() { grep -qF -- "$1" "$w/calls"; }
at() { cat "$w/restarted" 2>/dev/null; }                      # uptime of the restart; more than one line is a fault
between() { [ "$(at | wc -l)" = 1 ] && [ "$(at)" -ge $1 ] && [ "$(at)" -le $2 ]; }
bad=0; count=0
t() { local name=$1; shift; count=$((count + 1)); if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; bad=1; sed 's/^/        /' "$w/run/log" "$w/out" 2>/dev/null | tail -n 40; echo "        restarted: $(at)"; fi; }
S='WIFI_SSID=home\nWIFI_PASS=secret-pw\n'

fresh 40 5000 "$S"; echo 60 > "$w/joins"; : > "$w/addr"; go watch
c() { ! opened && [ ! -e "$w/run/ap" ] && ! called 'wl ' && [ -z "$(at)" ] && grep -q 'not needed' "$w/run/log" && read u x < "$w/uptime" && [ "${u%.*}" -le 100 ]; }; t "joins normally: never opens, watch ends" c

fresh 40 5000 "$S"; echo 60 > "$w/joins"; go watch
t "access point but no address: opens" opened

fresh 40 9000 ''; go watch
c() { opened && [ -d "$w/run/ap" ] && [ -z "$(at)" ] && called "udhcpd $w/run/udhcpd.conf" && called 'ifconfig wlan0 192.168.4.1 netmask 255.255.255.0 up' && ! kill -0 $dummy 2>/dev/null && read u x < "$w/uptime" && [ ${u%.*} -ge 9000 ]; }; t "no Wi-Fi set: opens, client programs stopped, no time limit (2.5 h)" c
c() { [ "$(<"$w/run/scan")" = '{"nets":[{"ssid":"neighbour","signal":50},{"ssid":"ab c","signal":100}]}' ] && ! grep -q neighbour "$w/run/log"; }; t "network list kept in the page's form, names not logged" c

fresh 40 5000 "$S"; go watch
c() { opened && between 820 860 && ! grep -q 'home\|secret-pw' "$w/run/log"; }; t "join fails: opens after 3 min, restart after 10 min with nobody" c

fresh 40 5000 "$S"; : > "$w/wl-bad"; go watch
c() { opened && called 'wl ap 0' && called 'dhd_helper iface wlan0 ssid spot-setup hidden n bgnmode bgn chan 6 amode open emode none'; }; t "first way fails: second way" c

fresh 40 5000 "$S"; : > "$w/hang"; go watch
c() { opened && grep -q 'wl nmode 1: 124' "$w/run/log"; }; t "a command that hangs is stopped and the rest goes on" c

fresh 40 5000 "$S"; : > "$w/wl-bad"; : > "$w/dhd-bad"; go watch
c() { ! opened && [ ! -e "$w/run/ap" ] && called 'wpa_supplicant -B' && called 'udhcpc -i wlan0' && between 2000 2100; }; t "both ways fail: normal Wi-Fi again, restart only after 30 more min" c

fresh 40 5000 "$S"; : > "$w/wl-bad"; : > "$w/dhd-bad"; echo 400 > "$w/joins"; : > "$w/addr"; go watch
c() { ! opened && called 'wpa_supplicant -B' && [ -z "$(at)" ]; }; t "both ways fail, router comes back: no restart" c

fresh 40 5000 ''; : > "$w/wl-bad"; : > "$w/dhd-bad"; go watch
c() { ! opened && [ ! -e "$w/run/ap" ] && [ -z "$(at)" ]; }; t "both ways fail, no Wi-Fi set: stops, no restart" c

fresh 40 9000 "$S"; echo 1000 > "$w/client"; go watch
c() { opened && between 1590 1620; }; t "a client holds it open: 10 min count from when it leaves" c

fresh 40 9000 "$S"; echo 99999 > "$w/client"; go watch
c() { opened && between 2020 2070; }; t "client all the time: closes at 30 min" c

fresh 500 9000 "$S"; go now
c() { opened && between 1100 1130; }; t "now: opens at once" c

fresh 500 9000 "$S"; : > "$w/wl-bad"; : > "$w/dhd-bad"; go now
c() { ! opened && between 500 520; }; t "now, both ways fail: restart" c

fresh 60 9000 "$S"; : > "$w/wl-bad"; : > "$w/dhd-bad"; touch "$w/xf/tries"; echo 200 > "$w/confirm"; go now
c() { between 200 210; }; t "never restarts before 180 s and before the start is confirmed" c

fresh 60 9000 "$S"; : > "$w/wl-bad"; : > "$w/dhd-bad"; go now
c() { between 180 190; }; t "never restarts before 180 s (no tries file, card version)" c

fresh 60 9000 "$S"; touch "$w/xf/tries"; go leave
c() { between 300 310; }; t "tries file that never goes: restarts at 5 min anyway" c

fresh 500 9000 "$S"; mkdir "$w/run/ap"; go now
c() { ! called 'wl ' && [ -z "$(at)" ] && [ -d "$w/run/ap" ]; }; t "already open: a second start does nothing" c

fresh 40 9000 ''; echo 3000 > "$w/save"; go watch
c() { opened && between 3590 3620; }; t "Wi-Fi saved but no restart asked: limits count from the save" c

fresh 40 9000 "$S"; echo "lo: 0" > "$w/netdev"; go watch
c() { ! opened && ! called 'wl ' && [ ! -e "$w/run/ap" ] && [ -z "$(at)" ]; }; t "Wi-Fi chip missing: nothing opened, no restart" c

# the page's api
api() { # api ACTION [BODY]
  printf '%s' "$2" | env XF="$w/xf" QUERY_STRING="$1" REQUEST_METHOD="$( [ -n "$2" ] && echo POST || echo GET )" HTTP_X_XF=1 CONTENT_LENGTH=${#2} \
    HTTP_COOKIE=xfh=0123456789abcdef0123456789abcdef bash --posix "$w/xf/www/cgi-bin/api" 2>/dev/null; }
session() { echo "0123456789abcdef0123456789abcdef 99999999999" > "$w/run/sessions"; }
waitfor() { local n; for n in $(seq 100); do "$@" && return 0; /usr/bin/sleep 0.05; done; return 1; }
fresh 500 9000 "${S}HA1=x\nNET_MODE=manual\nNET_IP=192.0.2.9\n"; session; mkdir "$w/run/ap"
c() { api scan | grep -q '^{"nets":\[\]}$' && echo '{"nets":[{"ssid":"n","signal":5}]}' > "$w/run/scan" && api scan | grep -q '^{"nets":\[{"ssid":"n","signal":5}\]}$'; }; t "api: scan answers the kept list" c
c() { api set $'WIFI_SSID=new\nWIFI_PASS=password1\n' >/dev/null; grep -q '^WIFI_SSID=new$' "$w/xf/config.txt" && grep -q '^NET_MODE=dhcp$' "$w/xf/config.txt"; }; t "api: Wi-Fi saved from the setup network goes back to DHCP" c
echo "100.00 0" > "$w/uptime"
c() { api action $'do=reboot\n' | grep -q '"ok":true' && waitfor test -s "$w/restarted" && between 180 190; }
t "api: restart asked at 100 s with the network open waits for 180 s" c
fresh 500 9000 "${S}HA1=x\nNET_MODE=manual\n"; session
c() { api set $'WIFI_SSID=new\nWIFI_PASS=password1\n' >/dev/null; grep -q '^NET_MODE=manual$' "$w/xf/config.txt"; }; t "api: normal saving keeps the fixed address" c
c() { api action $'do=ap\n' | grep -q '"ok":true' && waitfor opened && waitfor test -s "$w/restarted" && between 1100 1130; }; t "api: do=ap opens it" c
fresh 500 9000 "${S}HA1=x\n"
c() { api action $'do=ap\n' | grep -q '^{"auth":false' && ! called 'wl '; }; t "api: do=ap refused without signing in" c

# the status light: red and green in turns, about 1 s each (4 loops of half a second)
fresh 500 9000 "$S"; mkdir -p "$w/run/ap" "$w/gpio/gpio11" "$w/gpio/gpio6" "$w/isp/filter" "$w/isp/ae"; echo 40 > "$w/isp/ae/gain"
fake gpio_led <<<'echo "red $6" >> "$W/calls"'
fake usleep <<<'cat "$W/run/led" >> "$W/lights"; [ "$(wc -l < "$W/lights")" -ge 12 ] && kill $PPID; exit 0'
c() { CONF=$w/xf/config.txt XF_TEST_GPIO=$w/gpio XF_TEST_ISP=$w/isp PATH=$w/bin:$PATH timeout 10 bash --posix "$here/card/xiaofang/ir-led.sh" >/dev/null 2>&1
  [ "$(tr '\n' ' ' < "$w/lights")" = "red green green red red green green red red green green red " ]; }; t "status light: red and green in turns" c 2>/dev/null

# the Wi-Fi chip is missing: fast red and green, also while setup-ap.sh waits for it; back to normal when it is there
nochip() { # nochip INTERFACES: the lights that are on at each pause
  fresh 40 9000 "$S"; echo "$1" > "$w/netdev"; mkdir -p "$w/run/ap" "$w/gpio/gpio11" "$w/gpio/gpio6" "$w/isp/filter" "$w/isp/ae"; echo 40 > "$w/isp/ae/gain"; : > "$w/red"; rm -f "$w/lights"
  fake gpio_led <<<'echo "$6" > "$W/red"'
  fake usleep <<<'echo "$1 $(cat "$W/red")$(cat "$W/gpio/gpio6/value")" >> "$W/lights"; n=$(wc -l < "$W/lights"); [ $n = 20 ] && echo "wlan0: 0" > "$W/netdev"; [ $n -ge 32 ] && kill $PPID; exit 0'
  CONF=$w/xf/config.txt XF_TEST_GPIO=$w/gpio XF_TEST_ISP=$w/isp PATH=$w/bin:$PATH timeout 10 bash --posix "$here/card/xiaofang/ir-led.sh" >/dev/null 2>&1; }
c() { nochip 'lo: 0'; [ "$(sed -n 9,14p "$w/lights" | tr '\n' ' ')" = "250000 10 250000 01 250000 10 250000 01 250000 10 250000 01 " ] && [ "$(sed -n 28,32p "$w/lights" | grep -c 250000)" = 0 ]; }; t "Wi-Fi chip missing: fast red and green, normal again when it appears" c 2>/dev/null
c() { nochip 'wlan0: 0'; ! grep -q 250000 "$w/lights"; }; t "Wi-Fi chip there: never the fast light" c 2>/dev/null

[ $bad = 0 ] && echo "PASS: $count checks" || echo "FAILED"
exit $bad
