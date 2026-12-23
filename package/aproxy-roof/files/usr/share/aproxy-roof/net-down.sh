#!/bin/sh
# Возвращает сеть в исходное состояние, служба не нужна.
nft delete table inet aproxy-roof 2>/dev/null
for f in -4 -6; do
	while ip $f rule del pref 8910 2>/dev/null; do :; done
	ip $f route flush table 891 2>/dev/null
done
for s in aproxy-roof-xray aproxy-roof-test; do
	ubus call service delete "{\"name\":\"$s\"}" >/dev/null 2>&1
done
for f in ipv4 ipv6; do for p in udp tcp; do conntrack -D -f $f -p $p --reply-port-src 17853; done; done >/dev/null 2>&1
# Запрет снимается после остановки Xray
nft delete table inet guard_aproxy-roof 2>/dev/null
killall -q -HUP dnsmasq
exit 0
