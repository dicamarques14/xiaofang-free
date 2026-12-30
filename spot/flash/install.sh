#!/bin/bash
# Run from the PC, with the camera started from the card and SSH switched on in its page.
#   bash install.sh [camera address]        install in the camera's flash
#   bash install.sh [camera address] off    use the stock app again (on: back to ours)
#   bash install.sh pack                    only build the package, contact nothing
set -e
here=$(cd "$(dirname "$0")" && pwd); src=$here/../card/xiaofang
ip=; act=install
for a in "$@"; do case $a in off|on|pack) act=$a ;; *) ip=$a ;; esac; done
[ $act = pack ] || [ -n "$ip" ] || { echo "give the camera address"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
mkdir -p "$w/xiaofang/bin/spot"
[ -x "$src/bin/spot/mcu" ] || { echo "no bin/spot/mcu: the camera would restart every 5 minutes. Run build-mcu.sh first"; exit 1; }
cp "$src/bin/spot/video" "$src/bin/spot/mcu" "$w/xiaofang/bin/spot/"; cp "$src/bin/dropbearmulti" "$src/bin/settz" "$w/xiaofang/bin/"
[ -f "$src/bin/spot/play" ] && cp "$src/bin/spot/play" "$w/xiaofang/bin/spot/" || echo "no bin/spot/play: the speaker stays silent (build-play.sh)"
cp "$src"/{start,restart,mcu,md,rec,ir-led,sound,setup-ap,button}.sh "$src/osd-font.bin" "$here/boot.sh" "$w/xiaofang/"; cp -r "$src/www" "$w/xiaofang/"
cp "$here/on-camera.sh" "$w/"
# The stock boot script is not ours to publish. The first install takes it from the camera; ours is that one plus three lines.
stock=$(sed -n 's/^STOCK=\([0-9a-f]*\).*/\1/p' "$here/on-camera.sh")
if [ $act = install ] && [ ! -f "$here/rcS.stock" ]; then
  echo "Reading the stock boot script from the camera"
  ssh "root@$ip" 'cat /etc/init.d/rcS' > "$w/got"
  [ "$(md5sum < "$w/got" | cut -d' ' -f1)" = "$stock" ] || { echo "The camera's boot script is not the one of firmware 2.4.9.6, or was already changed: not installing"; exit 1; }
  mv "$w/got" "$here/rcS.stock"
fi
if [ -f "$here/rcS.stock" ]; then
  cp "$here/rcS.stock" "$w/"
  awk '$0 == "if [ -f /etc/iSC3S/executable ]; then" { n++
    print "# xiaofang-free from flash; the stock app only when it says no (see /etc/xiaofang/boot.sh)"
    print "if [ -x /etc/xiaofang/boot.sh ] && /etc/xiaofang/boot.sh check; then"; print "\t/etc/xiaofang/boot.sh run &"; print "el" $0; next } { print }
    END { exit n != 1 }' "$w/rcS.stock" > "$w/rcS" || { echo "unexpected stock boot script"; exit 1; }
fi
find "$w" -type f -exec chmod 755 {} +
(cd "$w" && find . -type f ! -name files.md5 -print0 | sort -z | xargs -0 md5sum | sed 's#  \./#  #' > files.md5)
tar -C "$w" --format=ustar --owner=0 --group=0 -cf "$here/spot-flash.tar" $(cd "$w" && ls)
echo "package: $(du -k "$here/spot-flash.tar" | cut -f1) KB, $(wc -l < "$w/files.md5") files"
[ $act = pack ] && exit 0
if [ $act = install ]; then
  echo "This writes to the camera's flash at $ip (settings partition /etc only) and removes the unused stock app copy there."
  echo "Have a backup of the whole flash before the first install. Keep the power on until it says INSTALLED."
  echo "Settings and SSH keys come from the card and replace any in flash."
  read -rp "Type yes to go on: " y; [ "$y" = yes ] || exit 1
fi
# the work goes on inside the camera even if this connection drops
ssh "root@$ip" "rm -rf /tmp/xfi /tmp/xfi.log && mkdir /tmp/xfi && tar -xf - -C /tmp/xfi || exit 1
( trap '' HUP PIPE; sh /tmp/xfi/on-camera.sh $act > /tmp/xfi.log 2>&1; echo \"exit \$?\" >> /tmp/xfi.log; rm -rf /tmp/xfi ) </dev/null >/dev/null 2>&1 &
n=0; until grep -q '^exit ' /tmp/xfi.log 2>/dev/null || [ \$n -ge 120 ]; do n=\$((n + 1)); sleep 1; done
cat /tmp/xfi.log; grep -q '^exit 0' /tmp/xfi.log" < "$here/spot-flash.tar"
