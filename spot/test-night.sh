#!/bin/bash
# Simulates the automatic night vision (auto() in ir-led.sh) on the PC, much faster than real time.
here=$(cd "$(dirname "$0")" && pwd); S=$(mktemp -d); trap 'rm -rf "${S:?}"' EXIT; mkdir -p "$S/run" "$S/isp/ae"
cat > "$S/t.sh" <<'X'
XF_TEST_LIB=1; XF_TEST_ISP=$S/isp; XF_TEST_RUN=$S/run; CONF=/dev/null; . $F
log() { :; }; eval "$(grep '^same=0; since=0; wait=' $F)"; GAIN_NIGHT=672; GAIN_DAY=300; ir_now=day; n=0; bad=0
light() { if [ -n "$1" ]; then echo $1 > $S/run/light; else rm -f $S/run/light; fi; }
gain() { echo $1 > $S/isp/ae/gain; }
one() { auto; [ $want = $ir_now ] || { ir_now=$want; n=$((n + 1)); }; }
run() { k=0; while [ $k -lt $1 ]; do one; k=$((k + 1)); done; }
# dark room: the IR light makes the picture bright; $2 = half seconds until the gain follows
dark() { k=0; while [ $k -lt $1 ]; do one; c=$((c + 1)); [ $ir_now = $was ] || { was=$ir_now; c=0; }; [ $c -ge $2 ] && { if [ $ir_now = day ]; then gain 853; else gain 64; fi; }; k=$((k + 1)); done; }
is() { if [ $2 -le $3 ]; then echo "PASS $1: $2"; else echo "FAIL $1: $2, at most $3"; bad=1; fi; }
till() { k=0; while [ $ir_now != $1 ] && [ $k -lt $2 ]; do one; k=$((k + 1)); done; echo $k > $S/k; }
light day; gain 200; run 600; is "sensor day, clicks" $n 0
light night; till night 100; is "sensor night, half seconds" $(cat $S/k) 6; gain 64; n=0; run 20000; is "night by sensor, clicks" $n 0
light day; till day 100; is "sensor day again, half seconds" $(cat $S/k) 6
for lag in 0 1 4; do for sv in day ''; do
  light $sv; ir_now=day; byimage=; same=0; since=100; wait=20; tried=; was=day; c=0; gain 853; n=0; dark 7200 $lag
  is "dark, sensor '${sv:-none}', lag $lag, clicks in 1 h" $n 24; n=0; dark 14400 $lag; is "  next 2 h" $n 10
done; done
gain 200; light day; till day 4000; is "light again, half seconds" $(cat $S/k) 3700
run 200; light night; till night 100; is "sensor still followed, half seconds" $(cat $S/k) 6
exit $bad
X
F=$here/card/xiaofang/ir-led.sh S=$S bash --posix "$S/t.sh"
