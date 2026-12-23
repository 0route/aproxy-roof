#!/bin/sh
# tests/unit.uc на ucode из образа OpenWrt, в bwrap без сети.
set -eu
cd "$(dirname "$0")/.."
C=$PWD/.cache; R=$C/rootfs; F=$PWD/package/aproxy-roof/files
. tools/versions
if [ ! -d "$R/bin" ]; then
	set -- $(sfdisk -J "$C/base.img" | python3 -Ic 'import json,sys;p=json.load(sys.stdin)["partitiontable"]["partitions"][1];print(p["start"],p["size"])')
	dd if="$C/base.img" of="$C/rootfs.sq" bs=512 skip="$1" count="$2" status=none
	tar --zstd -xf "$C"/dl/openwrt-imagebuilder-*.zst --strip-components=4 -C "$C/tools" --wildcards '*/staging_dir/host/bin/.unsquashfs4.bin'
	"$C/tools/.unsquashfs4.bin" -q -no-xattrs -d "$R" -f "$C/rootfs.sq" >/dev/null 2>&1 || true
fi
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; mkdir "$W/etc" "$W/w" "$W/run"
box() { bwrap --ro-bind "$R" / --dev /dev --proc /proc --tmpfs /tmp --bind "$W/run" /tmp/run/aproxy-roof --ro-bind "$PWD/tests" /tmp/t --bind "$W/w" /tmp/w \
	--tmpfs /etc --bind "$W/etc" /etc/aproxy-roof --tmpfs /usr/share/ucode --ro-bind "$F/usr/share/ucode/aproxy-roof" /usr/share/ucode/aproxy-roof --unshare-net --unshare-pid "$@"; }
box ucode /tmp/t/unit.uc
X=$C/geo
XRAY_LOCATION_ASSET=$X "$X/xray" run -test -c "$W/w/unit.json" >"$W/x.log" 2>&1 || { cat "$W/x.log"; exit 1; }; echo "ok   Xray $XRAY принял конфиг"
