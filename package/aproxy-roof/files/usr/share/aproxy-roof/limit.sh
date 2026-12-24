#!/bin/sh
# limit.sh секунды команда…: останавливает команду по времени.
# system() с пределом до OpenWrt 25.12.7 прячет от потомка SIGCHLD, и ujail не завершается
s=$1; shift
"$@" & p=$!
{ trap 'kill $z; exit' TERM; sleep "$s" & z=$!; wait $z; kill $p; } >/dev/null 2>&1 & w=$!
wait $p; rc=$?
kill $w 2>/dev/null
exit $rc
