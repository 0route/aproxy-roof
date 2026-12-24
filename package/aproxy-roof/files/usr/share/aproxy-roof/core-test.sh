#!/bin/sh
# Проверка конфига. Параметры: ядро, папка списков, конфиг.
# Конфиг собран из чужой подписки, поэтому без root и в песочнице.
# При нехватке памяти ядро закроет эту проверку первой
echo 900 > /proc/self/oom_score_adj
export XRAY_LOCATION_ASSET="$2" GOMEMLIMIT=80MiB GOGC=30
mb=$(awk '/^MemAvailable/ { print int($2 / 1024) }' /proc/meminfo)
if [ "${mb:-0}" -ge 700 ]; then GOMEMLIMIT=200MiB GOGC=400
elif [ "${mb:-0}" -ge 300 ]; then GOMEMLIMIT=120MiB GOGC=100; fi
umask 077
core=$1 geo=$2 conf=$3
case $core in
	*/sing-box) geo=/var/run/aproxy-roof/sets; mkdir -p $geo; set -- check -c "$conf" ;;
	*) set -- run -test -c "$conf" ;;
esac
exec ujail -n aproxy-roof-check -U aproxy-roof -G aproxy-roof -c -o -E -i -r "$core" -r "$geo" -r "$conf" -r /etc/ssl/certs \
	-e XRAY_LOCATION_ASSET -e GOMEMLIMIT -e GOGC -- "$core" "$@" >/var/run/aproxy-roof/test.log 2>&1
