#!/bin/bash
# PC only: simulates update-on-camera.sh in a temporary folder and cuts it off at every file operation.
# After each cut every file must be whole (old or new), the settings untouched, and a second run must finish the job.
here=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); trap 'rm -rf "${w:?}"' EXIT
mkdir -p "$w/bin" "$w/pkg/xiaofang/bin/spot" "$w/pkg/xiaofang/www"
for f in start.sh sound.sh md.sh boot.sh bin/spot/play www/app.js; do seq 1 900 | sed "s#^#: new $f #" > "$w/pkg/xiaofang/$f"; done
(cd "$w/pkg/xiaofang" && find . -type f | sed 's#^\./##' | sort | xargs md5sum > ../files.md5)
sed "s#^export PATH=.*#export PATH=$w/bin:/usr/bin:/bin#" "$here/update-on-camera.sh" > "$w/run.sh"
for c in cp mv rm mkdir chmod sync; do cat > "$w/bin/$c" <<W
#!/bin/bash
n=\$(<"$w/count"); n=\$((n + 1)); echo \$n > "$w/count"
if [ \$n = "\$CUT" ]; then [ $c = cp ] && head -c 100 "\$1" > "\$2"; kill -9 \$PPID; exit 1; fi
[ $c = sync ] && exit 0
exec /usr/bin/$c "\$@"
W
/usr/bin/chmod +x "$w/bin/$c"; done
fresh() { rm -rf "${w:?}/r"; mkdir -p "$w/r/www" "$w/r/ssh"; for f in start.sh md.sh boot.sh www/app.js; do echo "old $f" > "$w/r/$f"; done
  cp "$w/pkg/xiaofang/boot.sh" "$w/r/boot.sh"; echo WIFI_SSID=test > "$w/r/config.txt"; echo key > "$w/r/ssh/host_ed25519"; echo tok > "$w/r/sessions"; }
go() { echo 0 > "$w/count"; CUT=$1 XF_TEST_XF=$w/r XF_TEST_PKG=$w/pkg XF_TEST_FREE=${2:-364} bash --posix "$w/run.sh" > "$w/out" 2>&1; }
kept() { [ "$(cat "$w/r/config.txt" "$w/r/ssh/host_ed25519" "$w/r/sessions")" = $'WIFI_SSID=test\nkey\ntok' ]; }
complete() { (cd "$w/r" && md5sum -c "$w/pkg/files.md5" >/dev/null 2>&1) && kept && ! find "$w/r" -name '*.new' | grep -q .; }
whole() { kept && for f in start.sh md.sh boot.sh www/app.js; do [ "$(cat "$w/r/$f")" = "old $f" ] || cmp -s "$w/r/$f" "$w/pkg/xiaofang/$f" || return 1; done
  for f in sound.sh bin/spot/play; do [ ! -e "$w/r/$f" ] || cmp -s "$w/r/$f" "$w/pkg/xiaofang/$f" || return 1; done; }
bad=0
fresh; go 0 && complete && ! grep -q 'updated boot.sh' "$w/out" || { echo "FAIL plain update"; cat "$w/out"; exit 1; }
total=$(<"$w/count")
for ((i = 1; i <= total; i++)); do fresh; go $i; whole || { echo "FAIL unsafe, cut $i"; bad=1; }; go 0 && complete || { echo "FAIL second run, cut $i: $(tail -1 "$w/out")"; bad=1; }; done
go 0 && grep -q 'NOTHING TO CHANGE' "$w/out" || { echo "FAIL repeat"; bad=1; }
fresh; go 0 100; [ $? = 1 ] && whole && [ ! -e "$w/r/sound.sh" ] || { echo "FAIL no space"; bad=1; }
fresh; echo x >> "$w/pkg/xiaofang/md.sh"; go 0; [ $? = 1 ] && whole && [ ! -e "$w/r/sound.sh" ] || { echo "FAIL damaged package"; bad=1; }
sed -i '$d' "$w/pkg/xiaofang/md.sh"; echo "if" >> "$w/pkg/xiaofang/md.sh"; (cd "$w/pkg/xiaofang" && find . -type f | sed 's#^\./##' | sort | xargs md5sum > ../files.md5)
fresh; go 0; [ $? = 1 ] && grep -q "syntax error in md.sh" "$w/out" && whole && [ ! -e "$w/r/sound.sh" ] || { echo "FAIL syntax error"; bad=1; }
[ $bad = 0 ] && echo "PASS: $total cuts, all safe and repairable; no space, damaged package and broken script refused"
exit $bad
