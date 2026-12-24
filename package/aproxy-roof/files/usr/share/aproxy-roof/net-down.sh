#!/bin/sh
# Возвращает сеть в исходное состояние, служба не нужна.
nft delete table inet aproxy-roof 2>/dev/null
nft delete table inet via_aproxy-roof 2>/dev/null
for f in -4 -6; do
	while ip $f rule del pref 8910 2>/dev/null; do :; done
	ip $f route flush table 891 2>/dev/null
	for p in 8911 8912 8913; do while ip $f rule del pref $p 2>/dev/null; do :; done; done
	ip $f route flush table 892 2>/dev/null
	ip $f route flush table 893 2>/dev/null
done
for s in aproxy-roof-xray aproxy-roof-test aproxy-roof-lists; do
	ubus call service delete "{\"name\":\"$s\"}" >/dev/null 2>&1
done
for f in ipv4 ipv6; do for p in udp tcp; do conntrack -D -f $f -p $p --reply-port-src 17853; done; done >/dev/null 2>&1
# Запреты снимаются после остановки Xray
nft delete table inet guard_aproxy-roof 2>/dev/null
nft delete table inet block_aproxy-roof 2>/dev/null
killall -q -HUP dnsmasq
exit 0
