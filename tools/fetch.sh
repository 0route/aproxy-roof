#!/bin/sh
# Скачивает в .cache всё для сборки и стенда.
set -eu
cd "$(dirname "$0")/.."
. tools/versions
C=$PWD/.cache; mkdir -p "$C/dl" "$C/tools"
T="$OPENWRT_URL/targets/x86/64"
IMG=openwrt-$OPENWRT-x86-64-generic-squashfs-combined.img.gz
IB=openwrt-imagebuilder-$OPENWRT-x86-64.Linux-x86_64.tar.zst

get() { # с докачкой
	[ -s "$1.ok" ] && return 0
	for _ in $(seq 1 20); do curl -sSfL -C - -o "$1" "$2" && { echo ok > "$1.ok"; return 0; }; sleep 1; done
	return 1
}
cd "$C/dl"
# ARM для stand/run.sh -a
TA="$OPENWRT_URL/targets/armsr/armv8"
AIMG=openwrt-$OPENWRT-armsr-armv8-generic-squashfs-combined-efi.img.gz
AKER=openwrt-$OPENWRT-armsr-armv8-generic-kernel.bin
get sha256sums-arm "$TA/sha256sums"
get "$AIMG" "$TA/$AIMG"
get "$AKER" "$TA/$AKER"
printf "%s  %s\n" "$SUM_ARM_IMAGE" "$AIMG" "$SUM_ARM_KERNEL" "$AKER" | sha256sum -c -
KM=$(sed -n 's|.*\*\(kmods/[^/]*\)/index.json$|\1|p' sha256sums-arm)
get "$IMG" "$T/$IMG"
get "$IB" "$T/$IB"
printf "%s  %s\n" "$SUM_IMAGE" "$IMG" "$SUM_BUILDER" "$IB" | sha256sum -c -

cd "$C"
if [ ! -x tools/apk ]; then
	D=openwrt-imagebuilder-$OPENWRT-x86-64.Linux-x86_64
	tar --zstd -xf "dl/$IB" --strip-components=1 -C tools --one-top-level=ib \
		"$D/staging_dir/host/bin/.apk.bin" "$D/keys" "$D/repositories"
	cp tools/ib/staging_dir/host/bin/.apk.bin tools/apk
fi
gzip -dkc "dl/$IMG" > base.img.tmp 2>/dev/null || true   # gzip ругается на метаданные в конце образа
mv base.img.tmp base.img
gzip -dkc "dl/$AIMG" > base-arm.img.tmp 2>/dev/null || true
mv base-arm.img.tmp base-arm.img
cp "dl/$AKER" kernel-arm

fetch() { # архитектура, репозитории, пакеты
	arch=$1; repos=$2; shift 2
	R=$C/apk-$arch; mkdir -p "$R/keys" "$R/cache" "pkgs/$arch"
	cp tools/ib/keys/openwrt-25.12.pem "$R/keys/"
	A="tools/apk --root $R/root --arch $arch --keys-dir $R/keys --repositories-file $repos --cache-dir $R/cache"
	[ -d "$R/root/lib/apk" ] || { mkdir -p "$R/root"; $A add --initdb --usermode --no-scripts >/dev/null; }
	for i in 1 2 3 4 5 6 7 8; do
		$A update >/dev/null 2>&1 && $A fetch -o "pkgs/$arch" "$@" && return 0
		sleep 1
	done
	echo "не скачались пакеты $arch: $*" >&2; return 1
}
KMODS="kmod-nft-tproxy kmod-nf-tproxy kmod-nf-conntrack-netlink"
LIBS="conntrack libnetfilter-conntrack3 libnetfilter-cthelper0 libnetfilter-cttimeout1 libnetfilter-queue1 libnfnetlink0"
grep -vE '/(routing|telephony|video)/' tools/ib/repositories > "$C/repos-x86_64"
fetch x86_64 "$C/repos-x86_64" $KMODS $LIBS xray-core
printf "$OPENWRT_URL/packages/aarch64_cortex-a53/%s/packages.adb\n" base packages > "$C/repos-aarch64_cortex-a53"
fetch aarch64_cortex-a53 "$C/repos-aarch64_cortex-a53" $LIBS xray-core
echo "$TA/$KM/packages.adb" > "$C/repos-aarch64_generic"
fetch aarch64_generic "$C/repos-aarch64_generic" $KMODS
printf "%s  %s\n" "$SUM_XRAY_x86_64" "$(echo pkgs/x86_64/xray-core-$XRAY-r*.apk)" "$SUM_XRAY_aarch64_cortex_a53" "$(echo pkgs/aarch64_cortex-a53/xray-core-$XRAY-r*.apk)" | sha256sum -c -
# geoip, geosite и Xray для стенда
get "dl/Xray-$XRAY.zip" "https://github.com/XTLS/Xray-core/releases/download/v$XRAY/Xray-linux-64.zip"
mkdir -p geo && unzip -qoj "dl/Xray-$XRAY.zip" geoip.dat geosite.dat xray -d geo && chmod +x geo/xray
printf "%s  geo/xray\n" "$SUM_XRAY_PC" | sha256sum -c -
echo "готово: $C"
