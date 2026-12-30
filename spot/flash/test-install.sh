#!/bin/bash
# PC only: simulates on-camera.sh in a temporary folder and cuts it off at every file operation.
# After each cut the boot script must be the stock one, or ours with every file complete; a second run must then succeed.
here=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
mkdir -p "$w/pkg" "$w/bin"; tar -xf "$here/spot-flash.tar" -C "$w/pkg"
[ -f "$w/pkg/rcS.stock" ] || { echo "SKIPPED: needs the stock boot script (flash/rcS.stock), which install.sh reads from the camera"; exit 2; }
sed "s#^export PATH=.*#export PATH=$w/bin:/usr/bin:/bin#" "$w/pkg/on-camera.sh" > "$w/run.sh"
for c in cp mv rm mkdir chmod sync; do cat > "$w/bin/$c" <<W
#!/bin/bash
n=\$(<"$w/count"); n=\$((n + 1)); echo \$n > "$w/count"
if [ \$n = "\$CUT" ]; then
  # power cut: a copy in progress leaves half a file, a recursive delete leaves half a folder
  [ $c = cp ] && [ -f "\$1" ] && [ ! -d "\${@: -1}" ] && head -c 100 "\$1" > "\${@: -1}"
  [ $c = rm ] && [ -d "\$2" ] && /usr/bin/find "\$2" -name '*.sh' -delete
  kill -9 \$PPID; exit 1
fi
[ $c = sync ] && exit 0
exec /usr/bin/$c "\$@"
W
/usr/bin/chmod +x "$w/bin/$c"; done
echo 02:00:00:00:00:01 > "$w/mac"
fresh() { rm -rf "$w/r"; mkdir -p "$w/r/etc/init.d" "$w/r/etc/iSC3S" "$w/r/media/mmcblk0p1/xiaofang/ssh"; cp "$w/pkg/rcS.stock" "$w/r/etc/init.d/rcS"; echo app > "$w/r/etc/iSC3S/iSC3S"
  printf 'WIFI_SSID=test\nWIFI_PASS=testtest\n' > "$w/r/media/mmcblk0p1/xiaofang/config.txt"; echo k > "$w/r/media/mmcblk0p1/xiaofang/ssh/host_ed25519"; echo a > "$w/r/media/mmcblk0p1/xiaofang/ssh/authorized_keys"; }
go() { echo 0 > "$w/count"; CUT=$1 XF_TEST_MAC=$w/mac XF_TEST_ROOT=$w/r XF_TEST_PKG=$w/pkg XF_TEST_FREE=${2:-900} bash --posix "$w/run.sh" install > "$w/out" 2>&1; }
complete() { sed -n 's#  xiaofang/#  #p' "$w/pkg/files.md5" > "$w/c"; (cd "$w/r/etc/xiaofang" 2>/dev/null && md5sum -c "$w/c" >/dev/null 2>&1) && cmp -s "$w/r/etc/xiaofang/mac" "$w/mac" && cmp -s "$w/r/etc/xiaofang/config.txt" "$w/r/media/mmcblk0p1/xiaofang/config.txt"; }
safe() { cmp -s "$w/r/etc/init.d/rcS" "$w/pkg/rcS.stock" || { cmp -s "$w/r/etc/init.d/rcS" "$w/pkg/rcS" && complete; }; }
bad=0; cuts=0
for start in stock installed; do
  fresh; go 0; [ $? = 0 ] && complete && cmp -s "$w/r/etc/init.d/rcS" "$w/pkg/rcS" || { echo "FAIL plain install"; cat "$w/out"; exit 1; }
  [ $start = installed ] && go 0; total=$(<"$w/count")
  for ((i = 1; i <= total; i++)); do
    fresh; [ $start = installed ] && go 0
    go $i; cuts=$((cuts + 1)); safe || { echo "FAIL unsafe: $start, cut $i"; bad=1; }
    go 0 && complete && cmp -s "$w/r/etc/init.d/rcS" "$w/pkg/rcS" || { echo "FAIL second run: $start, cut $i: $(tail -1 "$w/out")"; bad=1; }
  done
done
fresh; go 0 300; safe && ! [ -e "$w/r/etc/xiaofang" ] || { echo "FAIL no space"; bad=1; }
fresh; rm "$w/r/media/mmcblk0p1/xiaofang/config.txt"; go 0; [ -f "$w/r/etc/iSC3S/iSC3S" ] && safe || { echo "FAIL no settings"; bad=1; }
fresh; echo x >> "$w/r/etc/init.d/rcS"; go 0; [ -f "$w/r/etc/iSC3S/iSC3S" ] || { echo "FAIL unknown rcS"; bad=1; }
fresh; echo 00:90:4c:11:22:33 > "$w/mac"; go 0; [ -f "$w/r/etc/iSC3S/iSC3S" ] || { echo "FAIL generic address"; bad=1; }
[ $bad = 0 ] && echo "PASS: $cuts cuts, all safe and repairable; no space, no settings and unknown boot script refused"
exit $bad
