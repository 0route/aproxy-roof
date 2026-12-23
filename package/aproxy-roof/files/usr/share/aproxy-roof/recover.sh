#!/bin/sh
# Возвращает прежние файлы после неудачного или прерванного обновления Xray.
# Код 1: вернулось не всё, копия остаётся до следующего запуска службы.
# -q: без записи результата.
P=/usr/lib/aproxy-roof/prev
cd "$P" || exit 0
find . -type f ! -name .job | (
	rc=0
	while read -r f; do
		n="/$f.aproxy-roof-new"
		[ "$f" -ef "/$f" ] && continue
		rm -f "$n"
		# Ссылка вместо копии: на флеше может не быть места
		{ ln "$f" "$n" 2>/dev/null || cp -p "$f" "$n"; } && mv -f "$n" "/$f" || { rm -f "$n"; rc=1; }
	done
	exit $rc
) || exit 1
sync
[ "${1:-}" = -q ] && exit 0
v=$(jsonfilter -i .job -e '@.version')
printf '{"version":"%s","result":"rolled_back","reason":"other"}' "$v" > /etc/aproxy-roof/update.json
# Сначала .job: без него папка не считается незавершённым обновлением
rm -f .job; sync
cd /; rm -rf "$P"
logger -t aproxy-roof "обновление прервалось, прежняя версия на месте"
