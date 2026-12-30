#!/bin/sh
# iSmartAlarm Spot: night vision and status lights. Reads the settings from $CONF every loop.
#   IR_MODE  = auto | on | off
#   LED_MODE = auto | green | red | off    (blue and orange, from the XiaoFang, mean green and red)
#              auto: red blinking while starting, green blinking while connecting, green when connected,
#                    red when something failed (no Wi-Fi set, or 1 minute without connecting),
#                    red and green in turns while the setup network is open, 1 s each,
#                    and 4 times faster when the Wi-Fi chip is missing (no wlan0): it needs a start from power off
#   The reset button (button.sh) comes before all of them while it is held, through $RUN/button: ap or reset.
# Pins as in the stock app: 11 = IR LEDs and IR-cut filter together (1 = night), 6 = green, gpio_led 3 = red.
# Auto goes by the light sensor when the microcontroller tells it (/tmp/xf/light, from bin/spot/mcu: day or night).
# Without that, or when it says day but the picture is dark, it goes by the image: in the dark the chip raises its
# gain (/proc/isp/ae/gain).
# Measured 29/12/2026: dim room 466 to 621, lens covered 686 (the chip's highest), IR LEDs on 64 with or without the cover.
GAIN_NIGHT=672   # at or above for about 3 s: night. Empty: auto stays on day
GAIN_DAY=300     # at or below for about 3 s with the IR LEDs on: try day
CONF=${CONF:-$(cd "$(dirname "$0")" && pwd)/config.txt}
G=${XF_TEST_GPIO:-/sys/class/gpio}
ISP=${XF_TEST_ISP:-/proc/isp}
RUN=${XF_TEST_RUN:-/tmp/xf}; mkdir -p $RUN
NETDEV=${XF_TEST_NETDEV:-/proc/net/dev}
CR=$(printf '\r')
log() { echo "$(TZ=UTC0 date '+%Y-%m-%d %H:%M:%S') $*" >> $RUN/log; }

settings() { # the shell's own read: each program started costs about 60 ms here. The first line of a key wins.
  ir_mode=; led_mode=; sat=
  while IFS= read -r l || [ -n "$l" ]; do l=${l%"$CR"}
    case $l in IR_MODE=*) ir_mode=${ir_mode:-${l#*=}} ;; LED_MODE=*) led_mode=${led_mode:-${l#*=}} ;; SATURATION=*) sat=${sat:-${l#*=}} ;; esac
  done < "$CONF"
}
pin_out() { [ -d $G/gpio$1 ] || echo $1 > $G/export; echo out > $G/gpio$1/direction; }   # also drives it low

ir() { # ir day | night
  echo $1 > $RUN/ir   # first: start.sh image leaves the colour alone at night
  if [ $1 = night ]; then echo 0 > $ISP/filter/saturation; echo 1 > $G/gpio11/value
  else echo 0 > $G/gpio11/value; echo ${sat:-64} > $ISP/filter/saturation; fi
}
led() { # led green | red | off: the other colour goes off first
  case $1 in
    green) gpio_led -n 3 -m 1 -v 0; echo 1 > $G/gpio6/value ;;
    red)   echo 0 > $G/gpio6/value; gpio_led -n 3 -m 1 -v 1 ;;
    *)     echo 0 > $G/gpio6/value; gpio_led -n 3 -m 1 -v 0 ;;
  esac >/dev/null
}
chip() { while read -r n; do case $n in wlan0:*) return 0 ;; esac; done < $NETDEV; return 1; }   # the driver is loaded before our start
# a fixed address is set before Wi-Fi joins: also require the access point
online() { iwconfig wlan0 2>/dev/null | grep -q 'Access Point: [0-9A-Fa-f][0-9A-Fa-f]:' && ifconfig wlan0 2>/dev/null | grep -q 'inet addr' && route -n | grep -q '^0\.0\.0\.0'; }

# The IR LEDs light the scene, so a low gain at night does not prove it is day. Day is tried, and when the dark comes
# back within 30 s the next try waits longer: 10, 20, 40 s and so on, up to every 30 minutes. That limits the clicks.
auto() { # sets $want; called every half second, counts in half seconds
  want=${ir_now:-day}; dark=; bright=; s=
  read s 2>/dev/null < $RUN/light
  if [ "$s" = day ]; then
    # once the picture has overruled the sensor, it decides until day has held for 30 s: changing over at every try
    # would forget the growing wait, and the filter would click all night
    [ $want = day ] && [ $since -ge 60 ] && byimage=
    if [ -n "$byimage" ]; then s=
    elif [ $want = day ]; then g=; read g 2>/dev/null < $ISP/ae/gain
      case $g in ''|*[!0-9a-fA-Fx]*) ;; *) [ -n "$GAIN_NIGHT" ] && [ -n "$GAIN_DAY" ] && [ $((g)) -ge $GAIN_NIGHT ] && s= ;; esac
    fi
  fi
  case $s in
    night) dark=1; first=6 ;;
    day) bright=1; first=6 ;;
    *) s=image; first=20
       [ -n "$GAIN_NIGHT" ] && [ -n "$GAIN_DAY" ] || { want=day; return 0; }
       g=; read g 2>/dev/null < $ISP/ae/gain
       case $g in ''|*[!0-9a-fA-Fx]*) return 0 ;; esac
       g=$((g)); [ $g -ge $GAIN_NIGHT ] && dark=1; [ $g -le $GAIN_DAY ] && bright=1; s="image, gain $g" ;;
  esac
  if [ "$first" != "$from" ]; then from=$first; same=0; since=0; wait=$first; tried=; fi   # sensor to image or back
  since=$((since + 1))
  if [ $want = day ]; then
    if [ -n "$dark" ]; then same=$((same + 1)); else same=0; fi
    if [ $since -ge 60 ]; then wait=$first; fi   # day has held: forget the earlier failed tries
    [ $same -ge 6 ] || return 0
    [ $since -lt 60 ] && [ -n "$tried" ] && { wait=$((wait * 2)); [ $wait -le 3600 ] || wait=3600; }
    want=night; byimage=; case $s in image*) byimage=1 ;; esac
  else
    if [ -n "$bright" ]; then same=$((same + 1)); else same=0; fi
    [ $same -ge 6 ] && [ $since -ge $wait ] || return 0
    want=day; tried=1
  fi
  same=0; since=0; log "night vision: $want ($s)"
}

[ -z "$XF_TEST_LIB" ] || return 0   # sourced by the simulation on the PC
for p in 11 6; do pin_out $p; done
GAIN_NIGHT=${GAIN_NIGHT:+$((GAIN_NIGHT))}; GAIN_DAY=${GAIN_DAY:+$((GAIN_DAY))}   # the chip writes 0x..
settings; ir_now=; led_now=; led off
same=0; since=0; wait=20; tried=; from=; byimage=
tick=0; loops=0; trying=0; up=; addr=; gone=0
while :; do
  settings
  case $ir_mode in on) want=night ;; off) want=day ;; *) auto ;; esac
  if [ "$want" != "$ir_now" ]; then ir $want; ir_now=$want; fi

  tick=$(( (tick + 1) % 4 ))   # blink: on 1.5 s, off 0.5 s
  hold=; read hold 2>/dev/null < $RUN/button; [ -z "$hold" ] || led_mode=hold-$hold   # settings reads led_mode again in the next loop
  case $led_mode in
    hold-ap) if [ $tick -lt 2 ]; then l=red; else l=green; fi ;;
    hold-*) if [ $((tick % 2)) = 0 ]; then l=red; else l=off; fi ;;   # half a second on, half off
    green|blue) l=green ;;
    red|orange) l=red ;;
    off) l=off ;;
    *) if [ $tick = 1 ]; then if chip; then gone=0; else gone=$((gone + 1)); fi; fi
       [ $tick = 1 ] && [ $gone = 0 ] && { up=; [ -d $RUN/ap ] || { online && up=1; }; }   # every 2 s: it starts five programs
       if [ $gone -ge 2 ]; then l=nochip; up=   # missing for 2 s, before the rest: setup-ap.sh also waits for the chip
       elif [ -d $RUN/ap ]; then if [ $tick -lt 2 ]; then l=red; else l=green; fi   # setup-ap.sh: the camera's own network
       elif [ -n "$up" ]; then l=green; trying=0
         if [ $((loops % 20)) = 0 ]; then   # the address on the card, to find the page; never in flash
           case $CONF in /etc/*) ;; *) a=$(ifconfig wlan0 | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
             [ -n "$a" ] && [ "$a" != "$addr" ] && printf 'http://%s\r\n' "$a" > "$(dirname "$CONF")/../endereco.txt" && addr=$a ;; esac
         fi
       elif [ -f $RUN/nowifi ]; then l=red
       elif [ -f $RUN/wifi ]; then trying=$((trying + 1)); if [ $trying -ge 120 ]; then l=red; else l=green-blink; fi
       else l=red-blink; fi ;;
  esac
  case $l in *-blink) if [ $tick != 0 ]; then want_led=${l%-blink}; else want_led=off; fi ;; *) want_led=$l ;; esac
  if [ $l = nochip ]; then
    echo nochip > $RUN/led; loops=$((loops + 1))
    led red; usleep 250000 2>/dev/null || sleep 1
    led green; led_now=green; usleep 250000 2>/dev/null || sleep 1
    continue
  fi
  # only on a change: gpio_led flickers the light when told the same thing again
  if [ "$want_led" != "$led_now" ]; then led $want_led; led_now=$want_led; fi
  echo ${l%-blink} > $RUN/led
  loops=$((loops + 1))
  usleep 500000 2>/dev/null || sleep 1
done
