#!/bin/sh
# Runs on the camera, sent by install.sh (PC side) into /tmp/xfi. Usage: on-camera.sh install | off | on
# Writes only to /etc (mtd4). Bootloader, kernel, system and rescue partitions are not touched.
# An interrupted install can simply be run again: the camera starts the stock way until the very last rename.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
R=${XF_TEST_ROOT:-}   # only for the simulation on the PC (test-install.sh); empty on the camera
T=${XF_TEST_PKG:-/tmp/xfi}
XF=$R/etc/xiaofang; RC=$R/etc/init.d/rcS; CARD=$R/media/mmcblk0p1/xiaofang
STOCK=d30adc558d557345bb90465750465426   # /etc/init.d/rcS of our camera, firmware 2.4.9.6
die() { echo "STOPPED: $*"; exit 1; }
free() { set -- $(df -k | grep ' /etc$' | tail -n 1); while [ $# -gt 3 ]; do shift; done; echo "$1"; }   # KB: third field from the end
sum() { md5sum "$1" 2>/dev/null | cut -d' ' -f1; }
swap() { # swap FILE TARGET: whole or not at all, also if the power goes
  cp "$1" "$2.new" && chmod 755 "$2.new" && sync && [ "$(sum "$2.new")" = "$(sum "$1")" ] && mv "$2.new" "$2" && sync
}

case "$1" in
off) touch $XF/off && sync && echo "The stock app starts from the next restart on."; exit ;;
on) rm -f $XF/off $XF/tries && sync && echo "xiaofang-free starts from flash from the next restart on."; exit ;;
install) ;;
*) echo "usage: on-camera.sh install | off | on"; exit 2 ;;
esac

# --- checks: nothing is changed up to the line below ---
if [ -z "$R" ]; then
  grep -q '^/dev/mtdblock4 /etc jffs2 rw' /proc/mounts || die "/etc is not the writable flash partition"
  ls -l /proc/[0-9]*/exe 2>/dev/null | grep -q '/etc/xiaofang/' && die "running from flash now: restart with the card in, then install"
  # a small tmpfs hides /root when SSH keys are in use; the system partition under it cannot change
  grep -q ' /root tmpfs' /proc/mounts || [ -f /root/etc_default/iSC3S/iSC3S ] || die "stock app missing from the system partition"
fi
( cd $T && md5sum -c files.md5 >/dev/null 2>&1 ) || die "files arrived damaged"
[ "$(sum $T/rcS.stock)" = $STOCK ] || die "wrong stock boot script in the package"
[ "$(sum $RC)" = $STOCK ] || grep -q '^# xiaofang-free from flash' $RC || die "boot script is not the expected one"
[ -f $R/etc/iSC3S/executable ] && die "the stock app runs from /etc/iSC3S here: not what was expected"
grep -q '^WIFI_SSID=.' $CARD/config.txt 2>/dev/null || die "no config.txt with Wi-Fi settings on the card"

mac=$(cat ${XF_TEST_MAC:-/sys/class/net/wlan0/address} 2>/dev/null)   # set by the stock app before the card took over
echo "$mac" | grep -Eiq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || die "cannot read the Wi-Fi address"
case $mac in 00:90:4c:*) die "Wi-Fi has the driver's generic address, not the camera's own" ;; esac

# --- from here on /etc changes ---
[ "$(sum $RC)" = $STOCK ] || swap $T/rcS.stock $RC || die "could not go back to the stock start"
rm -rf $XF $XF.new $RC.new $R/etc/iSC3S/iSC3S   # the last one is an unused copy; the system partition has its own
sync; [ -n "$R" ] || sleep 3
f=$(free); [ -n "$R" ] && f=${XF_TEST_FREE:-900}
case $f in ''|*[!0-9]*) die "cannot read the free space; the camera starts the stock way" ;; esac
echo "free in /etc: $f KB"
[ "$f" -ge 620 ] || die "needs 620 KB free; the camera starts the stock way"

mkdir $XF.new && cp -r $T/xiaofang/. $XF.new/ || { rm -rf $XF.new; die "copy failed; the camera starts the stock way"; }
cp $CARD/config.txt $XF.new/config.txt && chmod 600 $XF.new/config.txt || { rm -rf $XF.new; die "settings copy failed"; }
echo "$mac" > $XF.new/mac && [ "$(cat $XF.new/mac)" = "$mac" ] || { rm -rf $XF.new; die "Wi-Fi address not saved"; }
if [ -s $CARD/ssh/host_ed25519 ]; then
  mkdir $XF.new/ssh && cp $CARD/ssh/* $XF.new/ssh/ && chmod 700 $XF.new/ssh && chmod 600 $XF.new/ssh/* || { rm -rf $XF.new; die "SSH keys copy failed"; }
fi
sync
sed -n 's#  xiaofang/#  #p' $T/files.md5 > $T/check.md5
( cd $XF.new && md5sum -c $T/check.md5 >/dev/null 2>&1 ) && [ "$(sum $XF.new/config.txt)" = "$(sum $CARD/config.txt)" ] || { rm -rf $XF.new; die "files in flash do not match"; }
mv $XF.new $XF && sync || die "could not put the files in place"
swap $T/rcS $RC || die "boot script not replaced; the camera starts the stock way"
[ -n "$R" ] || echo "free in /etc: $(free) KB"
echo "INSTALLED"
