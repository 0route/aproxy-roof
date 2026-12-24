#!/bin/sh
# Установка и обновление Aproxy Roof, OpenWrt 25.12.
set -u
URL=${ROOF_URL:-https://github.com/@REPO@/releases/download/v@VERSION@}
@CHECK@
[ "$(id -u)" = 0 ] || { echo "Запустите от root. / Run as root." >&2; exit 1; }

# По умолчанию только Xray и страница. Остальное по выбору, позже его поставит сама страница
ask() {
	[ -z "$WANT" ] && [ -t 0 ] && [ "$1" = 65 ] || return 0
	echo
	echo "Что поставить дополнительно? Можно добавить и позже на странице. / Optional components:"
	echo "Свободно на роутере / Free: место / storage $free МБ, память / memory $(awk '/^MemAvailable/ { print int($2 / 1024) }' /proc/meminfo) МБ"
	echo "  1  WireGuard, 1 МБ / MB"
	echo "  2  AmneziaWG, 1 МБ / MB, github.com/Slava-Shchipunov/awg-openwrt"
	echo "  3  dnscrypt-proxy2, шифрованный DNS / encrypted DNS, 13 МБ / MB, память / memory 25 МБ / MB"
	echo "После 1 и 2 сеть роутера перезапустится. / The network restarts after 1 and 2."
	printf 'Номера через пробел, Enter: ничего. / Numbers, Enter for none: '
	read -r a
	for n in $a; do case "$n" in 1) WANT="$WANT wg" ;; 2) WANT="$WANT awg" ;; 3) WANT="$WANT dnscrypt" ;; esac; done
}

# В функции, чтобы оборванная загрузка ничего не выполнила
main() {
	roof_check "$1" || exit 1
	T=$(mktemp -d) || exit 1
	trap 'rm -rf "$T"' EXIT
	A=$T/aproxy-roof.apk
	ask "$1"
	apk update || echo "Часть репозиториев OpenWrt не ответила, пробуем без них. / Some feeds are unavailable." >&2
	# До OpenWrt 25.12.7 загрузчик не скачивает с GitHub: заголовок ответа не помещается в его буфер
	apk upgrade uclient-fetch libuclient20201210 >/dev/null 2>&1
	if ! wget -qO "$A" "$URL/aproxy-roof-@VERSION@.apk"; then
		echo "Пакет не скачался. Проверьте интернет и повторите. / Download failed." >&2; exit 1
	fi
	if [ "$(sha256sum < "$A" | cut -d' ' -f1)" != @SUM@ ]; then
		echo "Пакет скачался с ошибкой, установка отменена. Попробуйте ещё раз. / Checksum mismatch." >&2; exit 1
	fi
	cp /etc/apk/world "$T/world"
	# Зависимости с проверкой подписей. Без неё только свой пакет, его сумма уже проверена
	# Второй раз: сразу после загрузки роутера или на плохой связи пакет мог не скачаться
	if ! { apk add @DEPS@ || { sleep 5; apk add @DEPS@; }; } || ! apk add --allow-untrusted --no-network --force-missing-repositories "$A"; then
		cp "$T/world" /etc/apk/world
		apk add --no-network --force-missing-repositories >/dev/null 2>&1   # удалить то, что успело установиться
		if apk info -e aproxy-roof >/dev/null 2>&1; then echo "Обновить не получилось, работает прежняя версия. / Update failed." >&2
		else echo "Aproxy Roof не установлен, роутер работает как раньше. / Aproxy Roof was not installed." >&2; fi
		exit 1
	fi
	# Зависимости удалятся вместе с пакетом
	{ grep -v '^aproxy-roof' "$T/world"; echo aproxy-roof; } > "$T/new" && cat "$T/new" > /etc/apk/world
	for c in $WANT; do
		/usr/share/aproxy-roof/component.sh "$c" || echo "$c: не установилось, остальное работает. / $c was not installed." >&2
	done
	echo "Готово. Откройте страницу роутера: «Службы», «Aproxy Roof». / Done. Open Services, Aproxy Roof."
	echo "Купить подписку можно на aproxy.net. / Buy a subscription at aproxy.net."
}
WANT=
for a in "$@"; do
	case "$a" in --wg|--awg|--dnscrypt) WANT="$WANT ${a#--}" ;; esac
done
# МБ свободного места
if apk info -e aproxy-roof >/dev/null 2>&1; then main 20; else main 65; fi
