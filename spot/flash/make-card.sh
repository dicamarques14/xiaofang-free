#!/bin/bash
# Prepares spot/flash/card-update/: copy what is inside to an empty FAT32 card to update a camera that cannot be reached
# over the network. The camera installs it by itself about 10 s after power on. No settings and no Wi-Fi details are in it.
set -e
here=$(cd "$(dirname "$0")" && pwd); o=$here/card-update
bash "$here/install.sh" pack
rm -rf "${o:?}"; mkdir -p "$o/xfu"
tar -xf "$here/spot-flash.tar" -C "$o/xfu" xiaofang
cp "$here/update-on-camera.sh" "$o/xfu/"
(cd "$o/xfu/xiaofang" && find . -type f | sed 's#^\./##' | LC_ALL=C sort | xargs md5sum > ../files.md5)
# same estimate as update.sh: jffs2 compresses a little worse than gzip
(cd "$o/xfu/xiaofang" && find . -type f | sed 's#^\./##' | while read -r f; do z=$(($(gzip -c "$f" | wc -c) * 13 / 10)); s=$(wc -c < "$f"); echo "$((z < s ? z : s)) $f"; done) > "$o/xfu/sizes"
cat > "$o/snx_autorun.sh" <<'A'
#!/bin/sh
# iSmartAlarm Spot: updates xiaofang-free in the camera's flash from this card, then lets the normal start go on.
# The stock firmware runs this file when the card is mounted. Run again with nothing new, it changes nothing.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
C=$(cd "$(dirname "$0")" && pwd)
say() { echo "XF $(cut -d' ' -f1 /proc/uptime) card: $*" > /dev/console; }
work() {
  mkdir /tmp/xfu 2>/dev/null || return 0   # one at a time
  say "updating, keep the power on"
  if cp -r "$C/xfu/." /tmp/xfu/; then sh /tmp/xfu/update-on-camera.sh > /tmp/xfu.log 2>&1; r=$?; else echo "could not copy" > /tmp/xfu.log; r=1; fi
  rm -rf /tmp/xfu
  while read -r l; do say "$l"; done < /tmp/xfu.log
  # mcu.sh starts the new program 2 s after the old one ends; one that hangs ends here
  if [ $r = 0 ] && grep -q '^updated bin/spot/mcu' /tmp/xfu.log; then
    p=$(pidof mcu); [ -n "$p" ] && kill -9 $p
  fi
  # who has the microcontroller's port open: only mcu should
  sleep 4
  for d in /proc/[0-9]*; do
    ls -l $d/fd 2>/dev/null | grep -q ttyS1 && say "port open in ${d#/proc/}: $(sed -n 's/^Name:[^a-zA-Z]*//p' $d/status)"
  done
  say "done, exit $r. Remove the card with the power off"
}
( work ) </dev/null >/dev/null 2>&1 &
A
chmod 755 "$o/snx_autorun.sh"
echo "ready: $o"
