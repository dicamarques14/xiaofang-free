#!/usr/bin/env bash
# Run from the PC: updates xiaofang-free in the camera's flash over SSH, while it runs from flash. No card needed.
#   bash update.sh [camera address]
# Sends only our own files. Settings, passwords, SSH keys and sessions stay as they are. The camera restarts at the end.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); ip=${1:?give the camera address}
for f in play mcu; do [ -f "$here/../card/xiaofang/bin/spot/$f" ] || { echo "run build-$f.sh first"; exit 1; }; done
bash "$here/install.sh" pack
w=$(mktemp -d); trap 'rm -rf "${w:?}"' EXIT
tar -xf "$here/spot-flash.tar" -C "$w" xiaofang
cp "$here/update-on-camera.sh" "$w/"
(cd "$w/xiaofang" && find . -type f | sed 's#^\./##' | LC_ALL=C sort | xargs md5sum > ../files.md5)
# jffs2 compresses in 4 KB pieces, a little worse than gzip on the whole file: gzip plus 30 %, never more than the file
(cd "$w/xiaofang" && find . -type f | sed 's#^\./##' | while read -r f; do z=$(($(gzip -c "$f" | wc -c) * 13 / 10)); s=$(wc -c < "$f"); echo "$((z < s ? z : s)) $f"; done) > "$w/sizes"
echo "This writes changed files to /etc/xiaofang in the flash of $ip, then restarts the camera. Keep the power on."
read -rp "Type yes to go on: " y; [ "$y" = yes ] || exit 1
# the work goes on inside the camera even if this connection drops
tar -C "$w" --format=ustar --owner=0 --group=0 -cf - files.md5 sizes update-on-camera.sh xiaofang | ssh "root@$ip" "[ -f /tmp/xf/light ] || kill \$(pidof mcu) 2>/dev/null   # no answer from the microcontroller: a fresh mcu, or the board resets soon
rm -rf /tmp/xfu /tmp/xfu.log && mkdir /tmp/xfu && tar -xf - -C /tmp/xfu || exit 1
( trap '' HUP PIPE; sh /tmp/xfu/update-on-camera.sh > /tmp/xfu.log 2>&1; r=\$?; echo \"exit \$r\" >> /tmp/xfu.log; rm -rf /tmp/xfu; [ \$r = 0 ] && { sleep 5; sh /etc/xiaofang/restart.sh; } ) </dev/null >/dev/null 2>&1 &
n=0; until grep -q '^exit ' /tmp/xfu.log 2>/dev/null || [ \$n -ge 90 ]; do n=\$((n + 1)); sleep 1; done
cat /tmp/xfu.log; grep -q '^exit 0' /tmp/xfu.log"
