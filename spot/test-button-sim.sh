#!/bin/bash
# PC only: simulates button.sh with a fake pin and clock, cuts its reset off at every file operation, and checks the light.
#   bash test-button-sim.sh
# Each fake sleep moves the fake uptime forward and sets the pin from a list of times. The cases run in parallel.
# It proves the decisions only: which pin the button is on can only be seen on the camera (test-button.sh).
here=$(cd "$(dirname "$0")" && pwd); src=$here/card/xiaofang; w=$(mktemp -d); trap 'rm -rf "${w:?}"' EXIT
mkdir -p "$w/bin"
fake() { { echo '#!/bin/bash'; cat; } > "$w/bin/$1"; chmod +x "$w/bin/$1"; }
# the clock, in hundredths; $W/pin holds "TIME VALUE" lines, a value of x takes the pin away; at $W/end the watcher is stopped
cat > "$w/tick" <<'F'
read u x < "$W/uptime"; u=$((10#${u/./} + $1)); printf '%d.%02d 0\n' $((u / 100)) $((u % 100)) > "$W/uptime"
v=; while read t n; do [ $u -ge $((t * 10)) ] && v=$n; done < "$W/pin"
if [ "$v" = x ]; then rm -f "$W/gpio/gpio2/value"; elif [ -n "$v" ]; then echo $v > "$W/gpio/gpio2/value"; fi
z=-; [ -f "$W/run/button" ] && read z < "$W/run/button"; echo "$u $z" >> "$W/zones"
[ $u -ge $(($(<"$W/end") * 100)) ] && kill $PPID
exit 0
F
fake sleep <<<'set -- $((${1%.*} * 100)); . "${0%/*}/../tick"'
fake usleep <<<'set -- 25; . "${0%/*}/../tick"'
fake pidof <<<'exit 1'
# file operations: number $CUT is the power cut, number $FAIL only fails
for c in mv rm chmod sync mkdir rmdir; do fake $c <<F
n=\$((\$(<"\$W/count") + 1)); echo \$n > "\$W/count"; echo "\$n $c" >> "\$W/ops"
if [ \$n = "\$CUT" ]; then
  [ $c = rm ] && [ -n "\$3" ] && /usr/bin/rm -f "\$2"                  # half of the files gone
  [ $c = chmod ] && : > "\$2"                                          # written but not yet in flash
  kill -9 \$PPID; exit 1
fi
[ \$n = "\$FAIL" ] && exit 1
[ $c = sync ] && exit 0
exec /usr/bin/$c "\$@"
F
done

OLD=$'WIFI_SSID=home\nWIFI_PASS=secret-pw\nUSER=me\nHA1=secret-ha\nSSH=1\nSSH_HASH=secret-hash'
mk() { # mk CASE: a camera of its own, up for 500 s, with settings, keys and a save on the page that was cut off
  W=$w/$1; export W; mkdir -p "$W/xf/ssh" "$W/run" "$W/gpio/gpio2"; cp "$src/button.sh" "$W/xf/"
  sed "s#^RUN=.*#RUN=$W/run#" "$src/start.sh" > "$W/xf/start.sh"
  echo "$OLD" > "$W/xf/config.txt"; echo "$OLD" > "$W/xf/config.txt.new.77"; echo tok > "$W/xf/sessions"
  echo hostkey > "$W/xf/ssh/host_ed25519"; echo mykey > "$W/xf/ssh/authorized_keys"; echo 02:00:00:00:00:01 > "$W/xf/mac"
  echo 'read u x < "$W/uptime"; echo "$u" >> "$W/restarted"' > "$W/xf/restart.sh"
  echo 'echo x >> "$W/sounds"; [ ! -f "$W/hang" ] || exec /usr/bin/sleep 3' > "$W/xf/sound.sh"
  echo 'echo "$*" >> "$W/setup"' > "$W/xf/setup-ap.sh"
  echo in > "$W/gpio/gpio2/direction"; echo 1 > "$W/gpio/gpio2/value"; echo "500.00 0" > "$W/uptime"; echo 0 > "$W/count"
  : > "$W/pin"; : > "$W/ops"; : > "$W/zones"; echo 600 > "$W/end"; }
go() { { XF_TEST_RUN=$W/run XF_TEST_UPTIME=$W/uptime XF_TEST_GPIO=$W/gpio PATH=$w/bin:$PATH timeout 40 bash --posix "$W/xf/button.sh" ${1:-watch} > "$W/out" 2>&1; } 2>/dev/null; }
boot() { env -u CUT -u FAIL PATH="$w/bin:$PATH" bash --posix "$W/xf/start.sh" >/dev/null 2>&1; }   # any call of start.sh, as boot.sh makes before reading the settings

num() { cat "$W/$1" 2>/dev/null | wc -l; }
kept() { [ "$(cat "$W/xf/mac" "$W/xf/ssh/host_ed25519")" = $'02:00:00:00:00:01\nhostkey' ]; }
old() { kept && [ "$(<"$W/xf/config.txt")" = "$OLD" ] && [ -f "$W/xf/sessions" ] && [ -f "$W/xf/ssh/authorized_keys" ]; }
new() { kept && [ -s "$W/xf/config.txt" ] && ! grep -qv '^#' "$W/xf/config.txt" && [ ! -e "$W/xf/sessions" ] && [ ! -e "$W/xf/ssh/authorized_keys" ] &&
  ! ls "$W/xf" | grep -q 'config.txt.' && ! grep -rq secret "$W/xf" "$W/run"; }
clean() { [ ! -e "$W/run/button" ] && ! grep -q 'home\|secret\|mykey' "$W/run/log" 2>/dev/null; }
nothing() { old && clean && [ $(num restarted)$(num sounds)$(num setup) = 000 ]; }
ap() { /usr/bin/sleep 0.3; old && clean && [ $(num restarted)$(num sounds)$(num setup) = 011 ] && [ "$(<"$W/setup")" = now ]; }
reset() { new && clean && [ $(num restarted)$(num sounds)$(num setup) = 120 ]; }
seen() { grep -q " $1\$" "$W/zones"; }
only() { ! cut -d' ' -f2 "$W/zones" | grep -qvx -- "$(printf '%s\n' "$@")"; }

cases=()
t() { # t NAME CHECK: runs in the background, each in its own folder; the results are shown in order
  cases+=("$1"); ( mk "c${#cases[@]}"; if "$2"; then echo "ok    $1"; else echo "FAIL  $1"; { cat "$W/run/log" "$W/out"; tail -n 3 "$W/zones"; ls "$W" "$W/xf"; } 2>/dev/null | sed 's/^/        /'; fi > "$W/result" ) & }
hold() { printf '5100 0\n%s 1\n' $1 > "$W/pin"; go; }   # pressed at 510 s until $1 (tenths of a second)

c() { go; nothing && [ $(num zones) -le 101 ]; }; t "never pressed: nothing, one check per second" c
c() { hold 5110; nothing && only -; }; t "1 s: nothing" c
c() { hold 5148; nothing && only -; }; t "4.8 s: nothing, light unchanged" c
c() { hold 5155; ap && only - ap; }; t "5.5 s: setup network, one chime" c
c() { hold 5247; ap && only - ap; }; t "14.7 s: setup network" c
c() { hold 5260; nothing && seen ap && seen reset; }; t "16 s: nothing, the light may not have shown the change yet" c
c() { hold 5275; reset && seen ap && seen reset; }; t "17.5 s: reset, two chimes, one restart; both lights seen" c
c() { hold 5398; reset; }; t "29.8 s: reset" c
c() { hold 5410; nothing && seen reset && [ "$(tail -n 1 "$W/zones" | cut -d' ' -f2)" = - ]; }; t "31 s: nothing, light back to normal" c
# the limits themselves, on the zone the script chooses: the light and the action must change at the same moment
c() { hold 5430; awk '$2 == "ap" && !a { a = $1 } $2 == "reset" && !r { r = $1 } $2 == "-" && r && !o { o = $1 } END { exit !(a >= 51500 && a <= 51650 && r - a >= 975 && r - a <= 1025 && o - r >= 1500 && o - r <= 1625) }' "$W/zones"; }; t "zones change at 5, 15 and just over 30 s" c
c() { printf '5100 0\n' > "$W/pin"; echo 900 > "$W/end"; go; nothing && [ $(num zones) -le 550 ]; }; t "stuck for 6 minutes: nothing, slow checks again" c
c() { printf '5100 0\n5500 1\n5600 0\n5680 1\n' > "$W/pin"; go; ap; }; t "stuck, then released: works again" c
c() { echo 0 > "$W/gpio/gpio2/value"; echo '5200 1' > "$W/pin"; go; nothing && only -; }; t "pressed at start, released after 20 s: nothing" c
c() { echo 0 > "$W/gpio/gpio2/value"; printf '5200 1\n5300 0\n5380 1\n' > "$W/pin"; go; ap; }; t "pressed at start, released, pressed 8 s: setup network" c
c() { printf '5100 0\n5150 1\n5152 0\n5200 1\n5202 0\n5250 1\n5252 0\n5280 1\n' > "$W/pin"; go; reset; }; t "bounces of one check while held: still one hold (18 s)" c
c() { printf '5100 0\n5170 1\n5172 0\n5174 1\n5180 0\n5182 1\n' > "$W/pin"; go; ap; }; t "bounces on release: one action only" c
c() { printf '5100 0\n5140 1\n5150 0\n5190 1\n5200 0\n5240 1\n' > "$W/pin"; go; nothing; }; t "three presses of 4 s are not added up" c
c() { rm -r "$W/gpio/gpio2"; go; nothing && [ ! -e "$W/gpio/gpio2" ] && [ $(num zones) = 0 ]; }; t "missing pin: ends, exports nothing" c
c() { rm "$W/gpio/gpio2/value"; go; nothing && [ $(num zones) = 0 ]; }; t "unreadable pin: ends" c
c() { echo out > "$W/gpio/gpio2/direction"; hold 5300; nothing && [ $(num zones) = 0 ]; }; t "the pin is an output: ends" c
c() { printf '5100 0\n5300 x\n5400 1\n' > "$W/pin"; go; nothing && seen reset; }; t "pin goes away while held for 20 s: nothing" c
c() { printf '5100 0\n5200 x\n5210 0\n5300 1\n' > "$W/pin"; go; nothing; }; t "pin away and back still pressed: ignored until released" c
c() { mkdir "$W/run/ap"; hold 5200; nothing; }; t "setup network open, 10 s: nothing" c
c() { mkdir "$W/run/ap"; hold 5300; reset; }; t "setup network open, 20 s: reset" c
c() { : > "$W/hang"; hold 5300; new && [ $(num restarted) = 1 ]; }; t "a sound that hangs does not stop the restart" c
c() { mkdir "$W/run/conf.lock"; hold 5300; reset; }; t "lock left by a stuck save on the page: taken over" c
c() { hold 5300; [ ! -e "$W/xf/off" ] && [ -s "$W/xf/config.txt" ] && [ "$(stat -c %a "$W/xf/config.txt")" = 600 ] && { boot; reset; }; }; t "after the reset: settings file not empty (boot.sh), private, next start changes nothing" c
c() { /usr/bin/mkdir "$W/xf/config.txt.reset.new"; hold 5300; nothing && grep -q 'settings kept' "$W/run/log"; }; t "new settings cannot be written: old settings, no chime, no restart" c
c() { echo ap > "$W/run/button"; echo 502 > "$W/end"; go; nothing && only -; }; t "light file left by a killed watcher: removed at start" c

# the real reset, cut off or failing at each of its file operations
c() { local total i first=; hold 5300; reset || return 1
  # rm 1 is the start of watch; from the lock on it is the reset. The last rm is the exit
  first=$(sed -n 's/ mkdir$//p' "$W/ops" | tail -n 1); total=$(sed -n 's/ sync$//p' "$W/ops" | tail -n 1); [ $((total - first)) -ge 7 ] || return 1
  local base=$W olds=0 news=0
  for ((i = first; i <= total; i++)); do for how in CUT FAIL; do ( mk "${base##*/}-$i-$how"; export $how=$i; hold 5300; /usr/bin/sleep 0.1
    [ -s "$W/xf/config.txt" ] && kept || { echo "broken: $how $i"; exit; }
    # before the next start only whole files: the settings are the old ones or the new ones
    [ "$(<"$W/xf/config.txt")" = "$OLD" ] || ! grep -qv '^#' "$W/xf/config.txt" || { echo "mixed: $how $i"; exit; }
    [ $how = CUT ] || [ -e "$W/restarted" ] || old || { echo "failed without restart, but changed: $i"; exit; }
    boot; unset $how
    if old && [ ! -e "$W/xf/config.txt.reset" ]; then echo old; elif new; then echo new; else echo "neither: $how $i"; fi ) & done; done > "$W/cuts"
  wait; sort "$W/cuts" | uniq -c | tr '\n' ' ' > "$W/sum"
  ! grep -qvx 'old\|new' "$W/cuts" && grep -q old "$W/cuts" && grep -q new "$W/cuts" && [ "$(wc -l < "$W/cuts")" = $(((total - first + 1) * 2)) ] || { cat "$W/cuts" >> "$W/out"; return 1; }; }
t "reset cut off or failing at each file operation: old settings, or finished by the next start" c

# the real ir-led.sh: red and green in turns for ap, fast red for reset, also with the light switched off
light() { # light WHAT: the first 8 lights, half a second each
  mkdir -p "$W/gpio/gpio11" "$W/gpio/gpio6" "$W/isp/filter" "$W/isp/ae" "$W/b"; echo 40 > "$W/isp/ae/gain"; echo LED_MODE=off > "$W/xf/config.txt"; echo $1 > "$W/run/button"
  printf '#!/bin/bash\necho $6 > "$W/red"\n' > "$W/b/gpio_led"
  printf '#!/bin/bash\nread r < "$W/red"; read g < "$W/gpio/gpio6/value"; echo "$r$g" >> "$W/lights"\n[ "$(wc -l < "$W/lights")" -ge 8 ] && { rm "$W/run/button"; read g < "$W/run/led"; }\n[ "$(wc -l < "$W/lights")" -ge 10 ] && kill $PPID; exit 0\n' > "$W/b/usleep"; chmod +x "$W"/b/*
  { CONF=$W/xf/config.txt XF_TEST_GPIO=$W/gpio XF_TEST_ISP=$W/isp XF_TEST_RUN=$W/run PATH=$W/b:$PATH timeout 10 bash --posix "$src/ir-led.sh" >/dev/null 2>&1; } 2>/dev/null; tr '\n' ' ' < "$W/lights"; }
c() { [ "$(light ap)" = "10 01 01 10 10 01 01 10 00 00 " ]; }; t "light for ap: red and green in turns, then off again" c
c() { [ "$(light reset)" = "00 10 00 10 00 10 00 10 00 00 " ]; }; t "light for reset: fast red, then off again" c

# test-button.sh against a fake camera
c() { mkdir -p "$W/b" "$W/gpio/gpio6"; echo out > "$W/gpio/gpio6/direction"; echo 1 > "$W/gpio/gpio6/value"; chmod a-w "$W"/gpio/*/*
  printf '#!/bin/bash\necho "$1" > "$W/host"; G=$W/gpio SECS=2 exec bash --posix -s\n' > "$W/b/ssh"; printf '#!/bin/bash\nexec /usr/bin/sleep 0.1\n' > "$W/b/usleep"; chmod +x "$W"/b/*
  ( /usr/bin/sleep 0.6; echo 0 > "$W/v"; /usr/bin/mv -f "$W/v" "$W/gpio/gpio2/value"; /usr/bin/sleep 0.6; echo 1 > "$W/v"; /usr/bin/mv -f "$W/v" "$W/gpio/gpio2/value" ) &
  ! bash "$here/test-button.sh" >/dev/null && PATH=$W/b:$PATH bash "$here/test-button.sh" 192.0.2.1 > "$W/out" 2>&1 &&
    [ "$(<"$W/host")" = root@192.0.2.1 ] && grep -q 'GPIO 2: 1 to 0' "$W/out" && grep -q 'GPIO 2: 0 to 1' "$W/out" && grep -q 'GPIO 2 changed 2 times, now 1' "$W/out" && ! grep -q 'GPIO 6: 1 to' "$W/out"; }; t "test-button.sh: shows the pin that moves, writes to no pin" c

wait
bad=0; for ((i = 1; i <= ${#cases[@]}; i++)); do cat "$w/c$i/result"; grep -q '^ok' "$w/c$i/result" || bad=1; done
cat "$w"/c*/sum 2>/dev/null | sed 's/^/      cuts and failures:/'; echo
[ $bad = 0 ] && echo "PASS: ${#cases[@]} checks" || echo "FAILED"
exit $bad
