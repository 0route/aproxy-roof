#!/bin/sh
# Сборка и проверки в виртуальном роутере.
#   stand/run.sh              все проверки
#   stand/run.sh -t dns,ipv6  только названные, плюс установка и подключение
#   stand/run.sh -a           ARM в эмуляторе, медленно
#   stand/run.sh -a32         то же, 32 бита
#   stand/run.sh -k           не выключать после проверок, LuCI: http://127.0.0.1:8099
# Без sudo, сеть ПК не меняется.
set -eu
cd "$(dirname "$0")/.."
if [ ! -x .cache/tools/apk ] || [ ! -f .cache/base.img ] || [ ! -f .cache/kernel-arm ] || [ ! -f .cache/kernel-arm32 ] || [ ! -x .cache/tools/wg/usr/bin/wg ] || [ ! -x .cache/dl/sb/x/sing-box ] || ! ls .cache/pkgs/aarch64_cortex-a53/conntrack*.apk >/dev/null 2>&1; then tools/fetch.sh; fi
[ -x .cache/tools/quic ] || (cd stand/quic && go build -o ../../.cache/tools/quic .)
case " $* " in *" -k "*) socat TCP-LISTEN:8099,bind=127.0.0.1,reuseaddr,fork UNIX:"$PWD/.run/luci.sock" & trap 'kill $! 2>/dev/null' EXIT INT TERM ;; esac
unshare -Urnm --fork --pid --mount-proc --kill-child python3 stand/run.py "$@"
