// Перехват трафика: своя таблица nftables и правило маршрута.
// Настройки OpenWrt не меняются.
'use strict';

import * as fs from 'fs';
import { run, output } from 'aproxy-roof.util';
import { PORT_TPROXY, PORT_DNS } from 'aproxy-roof.xconf';

export const MARK = '0x8000000';      // бит, не занятый mwan3, pbr и sqm
const TABLE = '891', PREF = '8910';   // busybox ip знает таблицы до 1023

// Сети, которые идут мимо туннеля
const LOCAL4 = '0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, ' +
	'192.0.0.0/24, 192.168.0.0/16, 224.0.0.0/3';
const LOCAL6 = '::/127, fc00::/7, fe80::/10, ff00::/8';

function nft(text) {
	let p = fs.popen('nft -f - 2>&1', 'w');
	p.write(text);
	return p.close() === 0;
}

// IPv6 может быть выключен целиком
export function has6() {
	return index(fs.readfile('/proc/net/if_inet6') ?? '', '00000000000000000000000000000001 ') >= 0;
};

let families = () => has6() ? [ '-4', '-6' ] : [ '-4' ];

function route(del) {
	for (let f in [ '-4', '-6' ]) {
		// удаляем все копии и добавляем одну
		while (run('sh', '-c', `ip ${f} rule del pref ${PREF} 2>/dev/null`) == 0);
		run('sh', '-c', `ip ${f} route flush table ${TABLE} 2>/dev/null`);
		if (del || !(f in families()))
			continue;
		run('sh', '-c', `ip ${f} route add local default dev lo table ${TABLE} && ` +
			`ip ${f} rule add fwmark ${MARK}/${MARK} lookup ${TABLE} pref ${PREF}`);
	}
}

// Запрет для Xray: роутер, домашняя и служебные сети. Имя сайта может указывать на 127.0.0.1
// или 192.168.1.1, без запрета Xray открыл бы и их.
// Ответы домашним устройствам не затронуты.
export function guard(resolvers) {
	let list = (v6) => filter(resolvers, (a) => (index(a, ':') >= 0) == v6);
	let dns = (f, l) => length(l) ? `meta l4proto { tcp, udp } th dport 53 ${f} daddr { ${join(', ', l)} } return` : '';
	return nft(`
table inet guard_aproxy-roof
delete table inet guard_aproxy-roof
table inet guard_aproxy-roof {
	set local4 { type ipv4_addr; flags interval; elements = { ${LOCAL4} } }
	set local6 { type ipv6_addr; flags interval; elements = { ${LOCAL6} } }
	chain no {
		meta l4proto tcp reject with tcp reset
		reject
	}
	chain xray {
		ct direction reply return
		${dns('ip', list(false))}
		${dns('ip6', list(true))}
		fib daddr type local jump no
		ip daddr @local4 jump no
		ip6 daddr @local6 jump no
	}
	# Не «skuid != …»: у пакетов ядра (NDP) нет владельца,
	# условие на них не срабатывает, и они попадают под запрет.
	chain out {
		type filter hook output priority filter; policy accept;
		meta skuid "aproxy-roof" jump xray
	}
}
`);
};

// devices: домашние интерфейсы; own: серверы VPN, «адрес . порт»
export function up(devices, own) {
	let v4 = filter(own, (a) => index(a, ':') < 0), v6 = filter(own, (a) => index(a, ':') >= 0);
	let set = (list) => length(list) ? 'elements = { ' + join(', ', list) + ' }' : '';
	route(false);
	return nft(`
table inet aproxy-roof
delete table inet aproxy-roof
table inet aproxy-roof {
	set local4 { type ipv4_addr; flags interval; elements = { ${LOCAL4} } }
	set local6 { type ipv6_addr; flags interval; elements = { ${LOCAL6} } }
	set own4 { type ipv4_addr . inet_service; ${set(v4)} }
	set own6 { type ipv6_addr . inet_service; ${set(v6)} }

	chain lan {
		type filter hook prerouting priority mangle; policy accept;
		iifname != { ${join(', ', map(devices, (d) => '"' + d + '"'))} } return
		meta l4proto != { tcp, udp } return
		ct direction reply return
		ct state established,related ct mark and ${MARK} == 0 return comment "начатое до включения идёт как шло"
		fib daddr type { local, broadcast, multicast, anycast } return
		ip daddr @local4 return
		ip6 daddr @local6 return
		ip daddr . th dport @own4 return
		ip6 daddr . th dport @own6 return
		# Xray не слушает: метки нет, пакет идёт напрямую.
		meta nfproto ipv4 meta l4proto { tcp, udp } tproxy ip to 127.0.0.1:${PORT_TPROXY} meta mark set meta mark or ${MARK} ct mark set ct mark or ${MARK} accept
		meta nfproto ipv6 meta l4proto { tcp, udp } tproxy ip6 to [::1]:${PORT_TPROXY} meta mark set meta mark or ${MARK} ct mark set ct mark or ${MARK} accept
	}

	chain dns {
		type nat hook output priority -110; policy accept;
		meta skuid != "dnsmasq" return
		fib daddr type local return
		meta l4proto { tcp, udp } th dport 53 redirect to :${PORT_DNS}
	}
}
`);
};

export function down() {
	run('sh', '-c', 'nft delete table inet aproxy-roof 2>/dev/null');
	route(true);
	// Сбросить DNS-запросы, направленные на порт Xray, иначе имена не открываются ещё ~10 секунд
	run('sh', '-c', `for f in ipv4 ipv6; do for p in udp tcp; do conntrack -D -f $f -p $p --reply-port-src ${PORT_DNS}; done; done >/dev/null 2>&1`);
};

// Правила на месте? Сеть могли перезапустить.
export function check() {
	if (run('sh', '-c', 'nft list chain inet aproxy-roof lan >/dev/null 2>&1 && nft list chain inet guard_aproxy-roof out >/dev/null 2>&1') != 0)
		return false;
	for (let f in families())
		// busybox не показывает правило по номеру
		if (index(output(`ip ${f} rule show`) ?? '', `lookup ${TABLE}`) < 0 ||
		    !length(output(`ip ${f} route show table ${TABLE} 2>/dev/null`) ?? ''))
			return false;
	return true;
};

export function flush_dns() {
	run('sh', '-c', 'killall -q -HUP dnsmasq');
};
