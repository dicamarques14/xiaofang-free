#!/usr/bin/env bash
# Run from the PC: tests the IR LEDs, the IR-cut filter, the light sensor and the PIR over SSH. Takes about 1 minute.
#   bash test-ir-sensors.sh [camera address]
# Nothing is built and nothing is written to the camera's flash.
# Pins as used by the stock app (firmware 2.4.9.6): 11 = IR LEDs (and probably the IR-cut filter), 18 = light sensor, 10 = PIR.
set -euo pipefail
ip=${1:?give the camera address}
ssh "root@$ip" 'cat > /tmp/irtest.sh && sh /tmp/irtest.sh </dev/null; rm -f /tmp/irtest.sh' <<'EOF'
G=${G:-/sys/class/gpio}
SECS=${SECS:-40}
trap 'exit 1' HUP INT TERM PIPE   # a dropped connection must still run the EXIT trap below
# makes a pin available and shows how it was; $1 = pin
take() {
  [ -d $G/gpio$1 ] || echo $1 > $G/export 2>/dev/null
  dir=; val=
  read dir 2>/dev/null < $G/gpio$1/direction && read val 2>/dev/null < $G/gpio$1/value || { echo "GPIO $1: not available"; return 1; }
  echo "GPIO $1 was: $dir $val"
}

echo "camera on for $(cut -d. -f1 /proc/uptime) s"
echo "== IR LEDs and IR-cut filter: listen for clicks, look at the LEDs through a phone camera"
if take 11; then
  odir=$dir; oval=$val
  trap 'echo 0 > $G/gpio11/value; [ "$odir" = in ] && echo in > $G/gpio11/direction' EXIT
  echo out > $G/gpio11/direction
  for i in 1 2; do
    sleep 1
    echo ">> $i: ON for 5 s"; echo 1 > $G/gpio11/value; sleep 5
    echo ">> $i: off";        echo 0 > $G/gpio11/value; sleep 2
  done
  # leave the pin as it was found
  if [ "$odir" = in ]; then echo in > $G/gpio11/direction; else echo "$oval" > $G/gpio11/value; fi
  trap - EXIT
fi

echo "== sensors, $SECS s: cover the light sensor for 8 s, uncover it, then keep still and wave at the PIR"
l=; p=
for n in 18 10; do
  if take $n; then
    [ "$dir" = in ] || echo in > $G/gpio$n/direction
    [ $n = 18 ] && l=1 || p=1
  fi
done
ol=; op=; nl=0; np=0; t0=$(cut -d. -f1 /proc/uptime); t=0
while [ $t -lt $SECS ]; do
  t=$(( $(cut -d. -f1 /proc/uptime) - t0 ))
  if [ -n "$l" ] && read v < $G/gpio18/value && [ "$v" != "$ol" ]; then
    [ "$v" = 1 ] && s=bright || s=dark
    echo "$t s  light sensor: $v ($s)"; [ -n "$ol" ] && nl=$((nl + 1)); ol=$v
  fi
  if [ -n "$p" ] && read v < $G/gpio10/value && [ "$v" != "$op" ]; then
    [ "$v" = 1 ] && s=motion || s=still
    echo "$t s  PIR: $v ($s)"; [ -n "$op" ] && np=$((np + 1)); op=$v
  fi
  usleep 100000
done
echo "== done: light sensor changed $nl times, PIR changed $np times"
EOF
