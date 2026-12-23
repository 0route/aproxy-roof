#!/bin/sh
# Установка и обновление Aproxy Roof, OpenWrt 25.12.
set -u
URL=${ROOF_URL:-https://github.com/@REPO@/releases/download/v@VERSION@}
@CHECK@
[ "$(id -u)" = 0 ] || { echo "Запустите от root. / Run as root." >&2; exit 1; }

# В функции, чтобы оборванная загрузка ничего не выполнила
main() {
	roof_check "$1" || exit 1
	T=$(mktemp -d) || exit 1
	trap 'rm -rf "$T"' EXIT
	A=$T/aproxy-roof.apk
	if ! wget -qO "$A" "$URL/aproxy-roof-@VERSION@.apk"; then
		echo "Пакет не скачался. Проверьте интернет и повторите. / Download failed." >&2; exit 1
	fi
	if [ "$(sha256sum < "$A" | cut -d' ' -f1)" != @SUM@ ]; then
		echo "Пакет скачался с ошибкой, установка отменена. Попробуйте ещё раз. / Checksum mismatch." >&2; exit 1
	fi
	cp /etc/apk/world "$T/world"
	apk update || echo "Часть репозиториев OpenWrt не ответила, пробуем без них. / Some feeds are unavailable." >&2
	# Зависимости с проверкой подписей. Без неё только свой пакет, его сумма уже проверена
	if ! apk add @DEPS@ || ! apk add --allow-untrusted --no-network --force-missing-repositories "$A"; then
		cp "$T/world" /etc/apk/world
		apk add --no-network --force-missing-repositories >/dev/null 2>&1   # удалить то, что успело установиться
		if apk info -e aproxy-roof >/dev/null 2>&1; then echo "Обновить не получилось, работает прежняя версия. / Update failed." >&2
		else echo "Aproxy Roof не установлен, роутер работает как раньше. / Aproxy Roof was not installed." >&2; fi
		exit 1
	fi
	# Зависимости удалятся вместе с пакетом
	{ grep -v '^aproxy-roof' "$T/world"; echo aproxy-roof; } > "$T/new" && cat "$T/new" > /etc/apk/world
	echo "Готово. Откройте страницу роутера: «Службы», «Aproxy Roof». / Done. Open Services, Aproxy Roof."
}
# МБ свободного места
if apk info -e aproxy-roof >/dev/null 2>&1; then main 20; else main 65; fi
