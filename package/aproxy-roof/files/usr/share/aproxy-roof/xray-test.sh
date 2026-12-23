#!/bin/sh
# Проверка конфига. Параметры: Xray, папка списков, конфиг.
# Конфиг собран из чужой подписки, поэтому без root и в песочнице.
# При нехватке памяти ядро закроет эту проверку первой
echo 900 > /proc/self/oom_score_adj
export XRAY_LOCATION_ASSET="$2" GOMEMLIMIT=80MiB GOGC=30
umask 077
exec ujail -n aproxy-roof-check -U aproxy-roof -G aproxy-roof -c -o -E -i -r "$1" -r "$2" -r "$3" -r /etc/ssl/certs \
	-e XRAY_LOCATION_ASSET -e GOMEMLIMIT -e GOGC -- "$1" run -test -c "$3" >/var/run/aproxy-roof/test.log 2>&1
