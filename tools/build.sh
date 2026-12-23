#!/bin/sh
# Собирает out/aproxy-roof-X.Y.Z.apk и out/install.sh с суммой пакета.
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
mkdir "$F/usr/share/aproxy-roof/geo"; cp .cache/geo/geoip.dat .cache/geo/geosite.dat "$F/usr/share/aproxy-roof/geo/"
find "$F" -type d -exec chmod 755 {} +; find "$F" -type f -exec chmod 644 {} +
chmod 755 "$F/etc/init.d/aproxy-roof" "$F"/usr/share/aproxy-roof/*.sh
sed -i "s|@REPO@|$REPO|g" "$F/www/luci-static/resources/view/aproxy-roof/main.js"
echo "$PKG_VERSION" > "$F/usr/share/aproxy-roof/version"
mkdir "$W/s"; set --
for s in pre-install post-install post-upgrade pre-deinstall post-deinstall; do
	script package/aproxy-roof/scripts/$s "$W/s/$s"; set -- "$@" -s "$s:$W/s/$s"
done
rm -rf "$OUT"; mkdir -p "$OUT"
P=$OUT/aproxy-roof-$PKG_VERSION.apk
# unshare: владелец файлов должен быть root
unshare -r "$APK" mkpkg -F "$F" -o "$P" --compression deflate:9 -I "name:aproxy-roof" -I "version:$PKG_VERSION-r1" -I "arch:noarch" \
	-I "description:VPN by subscription link for the whole home" -I "maintainer:0route" -I "license:MIT" \
	-I "depends:!aproxy $DEPS" "$@"

script package/install.sh "$OUT/install.sh"
sed -i -e "s|@REPO@|$REPO|g" -e "s|@VERSION@|$PKG_VERSION|g" -e "s|@DEPS@|$DEPS|g" -e "s|@SUM@|$(sha256sum < "$P" | cut -d' ' -f1)|g" "$OUT/install.sh"
ls -l "$OUT" | awk 'NF > 5 { print $5, $9 }'
