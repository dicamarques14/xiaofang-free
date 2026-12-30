#!/bin/sh
# Runs on the camera, sent by update.sh into /tmp/xfu. Writes only the files that differ, only in /etc/xiaofang.
# Each file is first written whole beside the old one and checked, then renamed: after a power cut every file is
# complete, old or new, and the update can simply be run again.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
XF=${XF_TEST_XF:-/etc/xiaofang}; T=${XF_TEST_PKG:-/tmp/xfu}   # the test names are only for test-update.sh on the PC
die() { echo "STOPPED: $*"; exit 1; }
sum() { md5sum "$1" 2>/dev/null | cut -d' ' -f1; }
free() { set -- $(df -k | grep ' /etc$' | tail -n 1); while [ $# -gt 3 ]; do shift; done; echo "$1"; }   # KB: third field from the end

if [ -z "$XF_TEST_XF" ]; then
  grep -q '^/dev/mtdblock4 /etc jffs2 rw' /proc/mounts || die "/etc is not the writable flash partition"
  grep -q '^# xiaofang-free from flash' /etc/init.d/rcS || die "xiaofang-free is not installed in flash: use install.sh"
fi
[ -f $XF/start.sh ] && [ -s $XF/config.txt ] || die "no complete install in $XF: use install.sh"
( cd $T/xiaofang && md5sum -c $T/files.md5 >/dev/null 2>&1 ) || die "files arrived damaged"
grep -qE '  (config\.txt|mac|off|tries|sessions|ssh/.*)$' $T/files.md5 && die "the package holds settings"

for s in $T/xiaofang/*.sh $T/xiaofang/www/cgi-bin/api; do
  [ ! -f "$s" ] || sh -n "$s" 2>/dev/null || die "syntax error in ${s##*/}; nothing changed"
done

# leftovers of an interrupted update
while read -r s f; do rm -f "${XF:?}/${f:?}.new"; done < $T/files.md5
need=0; list=
while read -r s f; do
  [ "$(sum "$XF/$f")" = "$s" ] && continue
  # the flash compresses: update.sh sends an estimate for each file (bytes). Without one, the full size.
  n=$(sed -n "s#^\([0-9][0-9]*\) $f\$#\1#p" $T/sizes 2>/dev/null); [ -n "$n" ] || { set -- $(ls -l "$T/xiaofang/$f"); n=$5; }
  need=$((need + n / 1024 + 4)); list="$list $f"
done < $T/files.md5
[ -n "$list" ] || { echo "NOTHING TO CHANGE"; exit 0; }
f=${XF_TEST_FREE:-$(free)}
case $f in ''|*[!0-9]*) die "cannot read the free space; nothing changed" ;; esac
echo "to write: $need KB, free: $f KB"
[ "$f" -ge $((need + 80)) ] || die "not enough free space; nothing changed"

undo() { for f in $list; do rm -f "${XF:?}/${f:?}.new"; done; sync; die "$1; nothing changed"; }
for f in $list; do
  case $f in */*) mkdir -p "$XF/${f%/*}" ;; esac
  cp "$T/xiaofang/$f" "$XF/$f.new" && chmod 755 "$XF/$f.new" || undo "could not write $f"
done
sync
[ -n "$XF_TEST_XF" ] || echo 3 > /proc/sys/vm/drop_caches   # so the check reads the flash, not the memory
for f in $list; do [ "$(sum "$XF/$f.new")" = "$(sum "$T/xiaofang/$f")" ] || undo "$f did not arrive in flash"; done
for f in $list; do mv "$XF/$f.new" "$XF/$f" || die "could not replace $f: run the update again"; echo "updated $f"; done
sync
echo "UPDATED, restarting"
