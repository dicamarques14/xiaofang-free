#!/bin/bash
# Run from the PC: is the camera ready for install.sh? Reads only; its one test folder is in the camera's memory (/tmp).
# Never prints settings, only whether they are there. The result is also kept in check.txt.
here=$(cd "$(dirname "$0")" && pwd); ip=${1:?give the camera address}
ssh -o ConnectTimeout=8 "root@$ip" 'sh -s' <<'R' | tee "$here/check.txt"
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
bad=0; ok() { echo "ok    $*"; }; no() { echo "NO    $*"; bad=1; }
C=/media/mmcblk0p1/xiaofang
grep -q '^/dev/mtdblock4 /etc jffs2 rw' /proc/mounts && ok "/etc is the writable flash partition" || no "/etc mount is different"
[ "$(md5sum /etc/init.d/rcS | cut -d' ' -f1)" = d30adc558d557345bb90465750465426 ] && ok "boot script is the expected one" || no "boot script is different"
[ -f /etc/iSC3S/executable ] && no "stock app runs from /etc" || ok "stock app does not run from /etc"
if grep -q ' /root tmpfs' /proc/mounts; then echo "note  /root is covered, stock app copy not checked"
elif [ -f /root/etc_default/iSC3S/iSC3S ]; then ok "stock app is in the system partition"; else no "stock app missing"; fi
[ -d /etc/xiaofang ] && echo "note  /etc/xiaofang already exists"
ls -l /proc/[0-9]*/exe 2>/dev/null | grep -q '/etc/xiaofang/' && no "running from flash" || ok "not running from flash"
for k in WIFI_SSID WIFI_PASS USER HA1; do grep -q "^$k=." $C/config.txt 2>/dev/null && ok "$k set on the card" || no "$k not set on the card"; done
[ -s $C/ssh/host_ed25519 ] && ok "SSH key on the card" || echo "note  no SSH host key on the card"
echo "size  /etc: $(df -k | grep ' /etc$' | tail -n 1 | tr -s ' ')"
echo "size  removable stock copy: $(ls -l /etc/iSC3S/iSC3S 2>/dev/null | tr -s ' ' | cut -d' ' -f5) bytes before compression"
echo "size  /tmp: $(df -k | grep ' /tmp$' | tail -n 1 | tr -s ' ')"
t=/tmp/xf-check; rm -rf $t; mkdir -p $t/a/b && cd $t && echo x > a/b/f
md5sum a/b/f > sums && md5sum -c sums >/dev/null 2>&1 && ok "md5sum -c" || no "md5sum -c"
echo y > a/b/f; md5sum -c sums >/dev/null 2>&1 && no "md5sum -c misses damage" || ok "md5sum -c sees damage"
mkdir c && cp -r a/. c/ && [ -f c/b/f ] && ok "cp -r folder/." || no "cp -r folder/."
tar -cf t.tar a && mkdir d && tar -xf - -C d < t.tar && [ -f d/a/b/f ] && ok "tar from a pipe" || no "tar from a pipe"
( trap '' HUP PIPE ) 2>/dev/null && ok "trap" || no "trap"
cd /; rm -rf $t
[ $bad = 0 ] && echo "RESULT: ready" || echo "RESULT: not ready"
R
