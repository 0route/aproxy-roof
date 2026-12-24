# Проверка роутера для install.sh и pre-install.
roof_check() {
	. /etc/openwrt_release 2>/dev/null
	case "$DISTRIB_RELEASE" in
		25.12|25.12.*) ;;
		*) echo "Нужен OpenWrt 25.12. На этом роутере: ${DISTRIB_RELEASE:-другая прошивка}. / OpenWrt 25.12 is required." >&2; return 1 ;;
	esac
	case "$DISTRIB_ARCH" in
		aarch64_cortex-a53|aarch64_cortex-a72|aarch64_generic|arm_cortex-a7_neon-vfpv4|arm_cortex-a9_vfpv3-d16|arm_cortex-a15_neon-vfpv4|x86_64) ;;
		*) echo "Этот процессор не поддерживается: $DISTRIB_ARCH. / This CPU is not supported." >&2; return 1 ;;
	esac
	mem=$(awk '/^MemTotal/ { print int($2 / 1024) }' /proc/meminfo)
	if [ "$mem" -lt 200 ]; then
		echo "Мало памяти: нужно 256 МБ. / Not enough memory: 256 MB is required." >&2; return 1
	fi
	free=$(df -Pk /usr/lib | awk 'NR == 2 { print int($4 / 1024) }')
	need=${1:-40}
	# На NAND и NOR файлы сжимаются, места уходит вдвое меньше
	grep -qE ' /overlay (ubifs|jffs2) ' /proc/mounts && need=$(((need + 1) / 2))
	if [ "$free" -lt "$need" ]; then
		echo "Мало места: свободно $free МБ, нужно $need МБ. / Not enough space." >&2; return 1
	fi
	return 0
}
