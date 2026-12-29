#!/bin/sh
# Дополнительные части: wg, awg, dnscrypt. Ставятся, когда понадобились.
AWG_URL=${ROOF_AWG_URL:-https://github.com/Slava-Shchipunov/awg-openwrt/releases/download}
have() {
	case "$1" in
		wg) [ -f /lib/netifd/proto/wireguard.sh ] ;;
		awg) [ -f /lib/netifd/proto/amneziawg.sh ] ;;
		dnscrypt) [ -x /usr/sbin/dnscrypt-proxy ] ;;
	esac
}
case "$1" in wg|awg) need=2 ;; dnscrypt) need=18 ;; *) exit 2 ;; esac
have "$1" && exit 0
free=$(df -Pk /usr/lib | awk 'NR == 2 { print int($4 / 1024) }')
# На NAND и NOR файлы сжимаются
grep -qE ' /overlay (ubifs|jffs2) ' /proc/mounts && need=$(((need + 1) / 2))
[ "$free" -ge "$need" ] || exit 3
apk update >/dev/null 2>&1
case "$1" in
wg) apk add kmod-wireguard wireguard-tools luci-proto-wireguard || exit 1 ;;
dnscrypt)
	apk add dnscrypt-proxy2 || exit 1
	# Без списка программа берёт любые серверы каталога, в том числе частных лиц.
	# Эти держат известные организации, сайты они не фильтруют. Свой список не трогаем
	T=/etc/dnscrypt-proxy2/dnscrypt-proxy.toml
	grep -q '^[[:space:]]*server_names' $T || sed -i "/^listen_addresses/i server_names = ['quad9-doh-ip4-port443-nofilter-pri', 'quad9-dnscrypt-ip4-nofilter-pri', 'cloudflare', 'google']" $T
	/etc/init.d/dnscrypt-proxy enable
	/etc/init.d/dnscrypt-proxy restart ;;
awg)
	. /etc/openwrt_release
	T=$(mktemp -d) || exit 1
	trap 'rm -rf "$T"' EXIT
	# Модуль собран под точную версию ядра, к другому не подойдёт
	for n in kmod-amneziawg amneziawg-tools luci-proto-amneziawg; do
		f=${n}_v${DISTRIB_RELEASE}_${DISTRIB_ARCH}_$(echo "$DISTRIB_TARGET" | tr / _).apk
		wget -qO "$T/$f" "$AWG_URL/v$DISTRIB_RELEASE/$f"
		# 8: ответ 404, сборки нет. Остальное: не скачалось
		case $? in 0) ;; 8) exit 4 ;; *) exit 1 ;; esac
	done
	apk add --allow-untrusted "$T"/*.apk || exit 1 ;;
esac
have "$1" || exit 1
# Новый вид интерфейса netifd видит только после перезапуска
[ "$1" = dnscrypt ] || /etc/init.d/network restart
exit 0
