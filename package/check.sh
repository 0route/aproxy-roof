# Проверка роутера для install.sh и pre-install.
roof_check() {
	. /etc/openwrt_release 2>/dev/null
	case "$DISTRIB_RELEASE" in
		25.12|25.12.*) ;;
		*) echo "Нужен OpenWrt 25.12. На этом роутере: ${DISTRIB_RELEASE:-другая прошивка}. / OpenWrt 25.12 is required." >&2; return 1 ;;
	esac
	case "$DISTRIB_ARCH" in
		aarch64_cortex-a53|x86_64) ;;
		*) echo "Этот процессор не поддерживается: $DISTRIB_ARCH. / This CPU is not supported." >&2; return 1 ;;
	esac
	mem=$(awk '/^MemTotal/ { print int($2 / 1024) }' /proc/meminfo)
	if [ "$mem" -lt 200 ]; then
		echo "Мало памяти: нужно 256 МБ. / Not enough memory: 256 MB is required." >&2; return 1
	fi
	free=$(df -Pk /usr/lib | awk 'NR == 2 { print int($4 / 1024) }')
	if [ "$free" -lt "${1:-40}" ]; then
		echo "Мало места: свободно $free МБ, нужно ${1:-40} МБ. / Not enough space." >&2; return 1
	fi
	return 0
}
