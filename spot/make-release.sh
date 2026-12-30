#!/bin/bash
# Makes dist/xiaofang-free-VERSION.zip: the contents of a card for a camera with its stock software. Run the build-*.sh first.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); trap 'rm -rf "${w:?}"' EXIT
v=$(sed -n "s/^const VERSION = '\(.*\)';/\1/p" "$here/card/xiaofang/www/app.js"); [ -n "$v" ]
grep -q "\"version\":\"$v\"" "$here/card/xiaofang/www/cgi-bin/api" && grep -q "app.js?v=$v\"" "$here/card/xiaofang/www/index.html" || { echo "the version differs between app.js, api and index.html"; exit 1; }
cp "$here/card/snx_autorun.sh" "$w/"; mkdir -p "$w/xiaofang/bin/spot"
for f in dropbearmulti settz tlsd video spot/video spot/mcu spot/play; do cp "$here/card/xiaofang/bin/$f" "$w/xiaofang/bin/$f"; done
# by name, so that settings, keys and logs left in the folder never go in
cp "$here"/card/xiaofang/{start,restart,mcu,md,rec,ir-led,sound,setup-ap,button}.sh "$here/card/xiaofang/osd-font.bin" "$w/xiaofang/"
cp -r "$here/card/xiaofang/www" "$here/card/xiaofang/licenses" "$w/xiaofang/"
l=$here/../LICENSE; [ -f "$l" ] || l=$here/../upstream/xiaofang-free/LICENSE; cp "$l" "$w/xiaofang/licenses/LICENSE.txt"
printf 'SSID=\r\nPASSWORD=\r\nIP=\r\n' > "$w/wifi.txt"   # Windows line ends, for Notepad
find "$w" -type f -exec chmod 644 {} +; chmod 755 "$w"/*.sh "$w"/xiaofang/*.sh "$w"/xiaofang/www/cgi-bin/api; find "$w/xiaofang/bin" -type f -exec chmod 755 {} +
mkdir -p "$here/dist"; z=$here/dist/xiaofang-free-$v.zip; rm -f "$z"
(cd "$w" && zip -qr -X "$z" snx_autorun.sh wifi.txt xiaofang); (cd "$here/dist" && sha256sum "${z##*/}" > SHA256SUMS && cat SHA256SUMS)
