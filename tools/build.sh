#!/bin/sh
# Собирает out/aproxy-roof-X.Y.Z.apk, out/install.sh с суммой пакета, out/geosite.dat и out/geoip.dat.
# PKG_VERSION и OUT меняют версию и папку.
set -eu
cd "$(dirname "$0")/.."
V=${PKG_VERSION:-}; . tools/versions; PKG_VERSION=${V:-$PKG_VERSION}
APK=$PWD/.cache/tools/apk; OUT=${OUT:-$PWD/out}
[ -x "$APK" ] && [ -f .cache/geo/geosite.dat ] || { echo "сначала tools/fetch.sh" >&2; exit 1; }
printf "%s  %s\n" "$SUM_GEOIP" .cache/geo/geoip.dat "$SUM_GEOSITE" .cache/geo/geosite.dat | sha256sum -c --quiet -
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
umask 022
DEPS="xray-core kmod-nft-tproxy conntrack firewall4 dnsmasq luci-base procd-ujail ucode ucode-mod-fs ucode-mod-math ucode-mod-uci ucode-mod-ubus ucode-mod-uloop ucode-mod-uclient ca-bundle jsonfilter"

script() {
	awk 'FNR == NR { c = c $0 "\n"; next } /^@CHECK@$/ { printf "%s", c; next } { print }' package/check.sh "$1" > "$2"
}

F=$W/files
cp -r package/aproxy-roof/files "$F"
mkdir "$F/usr/share/aproxy-roof/geo"; for f in geoip geosite; do python3 -I tools/geo.py .cache/geo/$f.dat "$F/usr/share/aproxy-roof/geo/$f.dat"; done
echo "${GEO_FROM:-https://github.com/$REPO/releases/download/v$PKG_VERSION}" > "$F/usr/share/aproxy-roof/geo-url"
find "$F" -type d -exec chmod 755 {} +; find "$F" -type f -exec chmod 644 {} +
chmod 755 "$F/etc/init.d/aproxy-roof" "$F"/usr/share/aproxy-roof/*.sh
sed -i "s|@REPO@|$REPO|g" "$F/www/luci-static/resources/view/aproxy-roof/main.js"
echo "$PKG_VERSION" > "$F/usr/share/aproxy-roof/version"
SB=${SINGBOX_FROM:-$SINGBOX_URL/v$SINGBOX}
sb() { # архитектура OpenWrt, архитектура Go, сумма, размер архива, размер программы
	N=sing-box-$SINGBOX-linux-$2
	printf '"%s":{"version":"%s","url":"%s/%s.tar.gz","file":"%s/sing-box","sum":"%s","size":%s,"full":%s}' "$1" "$SINGBOX" "$SB" "$N" "$N" "$3" "$4" "$5"
}
J=$(sb x86_64 amd64 "$SUM_SINGBOX_amd64" 36313233 100343932)
for a in aarch64_cortex-a53 aarch64_cortex-a72 aarch64_generic; do J="$J,$(sb $a arm64 "$SUM_SINGBOX_arm64" 33103322 93323388)"; done
for a in arm_cortex-a7_neon-vfpv4 arm_cortex-a9_vfpv3-d16 arm_cortex-a15_neon-vfpv4; do J="$J,$(sb $a armv7 "$SUM_SINGBOX_armv7" 33882709 92930172)"; done
echo "{$J}" > "$F/usr/share/aproxy-roof/sing-box.json"
mkdir "$W/s"; set --
for s in pre-install post-install post-upgrade pre-deinstall post-deinstall; do
	script package/aproxy-roof/scripts/$s "$W/s/$s"; set -- "$@" -s "$s:$W/s/$s"
done
rm -rf "$OUT"; mkdir -p "$OUT"
# Полные файлы прикладываются к выпуску, роутер берёт из них недостающие разделы
cp .cache/geo/geoip.dat .cache/geo/geosite.dat "$OUT/"
P=$OUT/aproxy-roof-$PKG_VERSION.apk
# unshare: владелец файлов должен быть root
unshare -r "$APK" mkpkg -F "$F" -o "$P" --compression deflate:9 -I "name:aproxy-roof" -I "version:$PKG_VERSION-r1" -I "arch:noarch" \
	-I "description:VPN by subscription link for the whole home" -I "maintainer:0route" -I "license:MIT" \
	-I "depends:!aproxy $DEPS" "$@"

script package/install.sh "$OUT/install.sh"
sed -i -e "s|@REPO@|$REPO|g" -e "s|@VERSION@|$PKG_VERSION|g" -e "s|@DEPS@|$DEPS|g" -e "s|@SUM@|$(sha256sum < "$P" | cut -d' ' -f1)|g" "$OUT/install.sh"
ls -l "$OUT" | awk 'NF > 5 { print $5, $9 }'
