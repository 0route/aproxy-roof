// Перехват трафика: своя таблица nftables и правило маршрута.
// Настройки OpenWrt не меняются.
'use strict';

import * as fs from 'fs';
import { run, output } from 'aproxy-roof.util';
import { PORT_TPROXY, PORT_DNS, PORT_FETCH, VIA, VIA_CHECK, SPARE } from 'aproxy-roof.xconf';

export const MARK = '0x8000000';      // бит, не занятый mwan3, pbr и sqm
const TABLE = '891', PREF = '8910';   // busybox ip знает таблицы до 1023
const VIA_TABLE = '892', VIA_PREF = '8911', CHECK_PREF = '8912';
const SPARE_TABLE = '893', SPARE_PREF = '8913';   // метка SPARE есть и в nftables.d/chain-post/forward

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

let has_route = (table, dev) => index(output(`ip -4 route show table ${table} 2>/dev/null`) ?? '', `dev ${dev} `) >= 0;

// closed: подключения сейчас нет, помеченное не должно уйти через провайдера
function spare_route(o, closed) {
	// Всё на месте: не разбираем, иначе на миг помеченное пошло бы через провайдера
	if (o && has_route(SPARE_TABLE, o.dev) && (!o.gw4 || index(output(`ip -4 route show table ${SPARE_TABLE}`) ?? '', `via ${o.gw4} `) >= 0) && index(output('ip -4 rule show') ?? '', `lookup ${SPARE_TABLE}`) >= 0)
		return;
	for (let f in [ '-4', '-6' ]) {
		while (run('sh', '-c', `ip ${f} rule del pref ${SPARE_PREF} 2>/dev/null`) == 0);
		run('sh', '-c', `ip ${f} route flush table ${SPARE_TABLE} 2>/dev/null`);
		if (!o && !closed || !(f in families()))
			continue;
		let gw = f == '-6' ? o?.gw6 : o?.gw4;
		run('sh', '-c', `ip ${f} route add unreachable default metric 9000 table ${SPARE_TABLE}`);
		if (o && (f == '-4' || o.v6))
			run('sh', '-c', `ip ${f} route add default ${gw ? 'via ' + gw : ''} dev ${o.dev} ${gw ? 'onlink' : ''} metric 10 table ${SPARE_TABLE}`);
		run('sh', '-c', `ip ${f} rule add fwmark ${SPARE}/${SPARE} lookup ${SPARE_TABLE} pref ${SPARE_PREF}`);
	}
}

// Запрет выходить мимо VPN. up: VPN работает, и мимо идут только серверы VPN и не TCP/UDP.
// Без него закрыто всё, вместе с DNS: иначе имена сайтов увидел бы провайдер.
// spare: запасное подключение { dev, gw4, gw6, v6 }, дом идёт через него, остальное закрыто
// closed: ядро само отправляет часть трафика в запасное подключение, а его сейчас нет
export function block(devices, skip, up, own, spare, closed) {
	spare_route(spare, closed);
	let set = (v6) => { let l = filter(own, (a) => (index(a, ':') >= 0) == v6); return length(l) ? 'elements = { ' + join(', ', l) + ' }' : ''; };
	let mine = `iifname != { ${join(', ', map(devices, (d) => '"' + d + '"'))} } return
		${length(skip) ? 'ether saddr { ' + join(', ', skip) + ' } return' : ''}`;
	return nft(`
table inet block_aproxy-roof
delete table inet block_aproxy-roof
table inet block_aproxy-roof {
	set local4 { type ipv4_addr; flags interval; elements = { ${LOCAL4} } }
	set local6 { type ipv6_addr; flags interval; elements = { ${LOCAL6} } }
	set own4 { type ipv4_addr . inet_service; ${set(false)} }
	set own6 { type ipv6_addr . inet_service; ${set(true)} }
	chain lan {
		type filter hook forward priority filter - 1; policy accept;
		${mine}
		ct direction reply return
		ip daddr @local4 return
		ip6 daddr @local6 return
		${spare ? `oifname "${spare.dev}" tcp flags syn tcp option maxseg size set rt mtu
		oifname "${spare.dev}" meta mark and ${SPARE} != 0 return` : ''}
		${up ? 'meta l4proto != { tcp, udp } return\n		ip daddr . th dport @own4 return\n		ip6 daddr . th dport @own6 return' : ''}
		meta l4proto tcp reject with tcp reset
		reject
	}
	chain dns {
		type filter hook input priority filter - 1; policy accept;
		${up || spare ? 'return' : mine + '\n		meta l4proto { tcp, udp } th dport 53 reject'}
	}
	${spare ? `chain spare_mark {
		type filter hook prerouting priority mangle; policy accept;
		${mine}
		ct direction reply return
		fib daddr type { local, broadcast, multicast, anycast } return
		ip daddr @local4 return
		ip6 daddr @local6 return
		meta mark set meta mark or ${SPARE}
	}
	chain spare_nat {
		type nat hook postrouting priority srcnat - 1; policy accept;
		oifname "${spare.dev}" meta mark and ${SPARE} != 0 masquerade
	}` : ''}
}
`);
};

// Flow offloading ведёт начатые соединения мимо цепочек, запрет их не видит. Без записи conntrack ускорение прекращается
export function cut_offloaded() {
	run('sh', '-c', 'nft list flowtables 2>/dev/null | grep -q "flowtable " && conntrack -F >/dev/null 2>&1');
};

export function unblock() {
	spare_route(null);
	run('sh', '-c', 'nft delete table inet block_aproxy-roof 2>/dev/null');
};

export function blocking(spare) {
	if (spare && !has_route(SPARE_TABLE, spare.dev))
		return false;
	return run('sh', '-c', 'nft list chain inet block_aproxy-roof lan >/dev/null 2>&1') == 0;
};

// devices: домашние интерфейсы; own: серверы VPN, «адрес . порт»
// skip: MAC устройств, которые идут мимо VPN
export function up(devices, own, skip) {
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
		${length(skip) ? 'ether saddr { ' + join(', ', skip) + ' } return' : ''}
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
		meta skuid 0 meta skgid "aproxy-roof" fib daddr type != local tcp dport { 80, 443 } redirect to :${PORT_FETCH} comment "загрузки службы"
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

let rule_del = (f, pref) => { while (run('sh', '-c', `ip ${f} rule del pref ${pref} 2>/dev/null`) == 0); };
let rule_add = (f, mark, pref) => run('sh', '-c', `ip ${f} rule add fwmark ${mark}/${mark} lookup ${VIA_TABLE} pref ${pref}`);

// Выход прямого маршрута. o: { dev, gw4, gw6, v6 } или null.
// Интерфейс пропал: ядро удалит его маршрут, и останется запрет, а не выход через провайдера.
// Без правила 8911 метка ничего не меняет, и устройства идут через провайдера
function via_devices(dev, devices, macs) {
	return nft(`
table inet via_aproxy-roof {
	set local4 { type ipv4_addr; flags interval; elements = { ${LOCAL4} } }
	set local6 { type ipv6_addr; flags interval; elements = { ${LOCAL6} } }
	chain lan {
		type filter hook prerouting priority mangle; policy accept;
		iifname != { ${join(', ', map(devices, (d) => '"' + d + '"'))} } return
		ether saddr != { ${join(', ', macs)} } return
		ct direction reply return
		fib daddr type { local, broadcast, multicast, anycast } return
		ip daddr @local4 return
		ip6 daddr @local6 return
		meta mark set meta mark or ${VIA}
	}
	chain mss {
		type filter hook forward priority mangle; policy accept;
		oifname "${dev}" tcp flags syn tcp option maxseg size set rt mtu
	}
	chain out {
		type nat hook postrouting priority srcnat - 1; policy accept;
		oifname "${dev}" meta mark and ${VIA} != 0 masquerade
	}
}
`);
}

// devices: домашние интерфейсы, macs: устройства, которые идут этим маршрутом без VPN
export function via(o, devices, macs) {
	run('sh', '-c', 'nft delete table inet via_aproxy-roof 2>/dev/null');
	for (let f in [ '-4', '-6' ]) {
		rule_del(f, VIA_PREF);
		rule_del(f, CHECK_PREF);
		run('sh', '-c', `ip ${f} route flush table ${VIA_TABLE} 2>/dev/null`);
	}
	if (!o)
		return true;
	let ok = true;
	for (let f in families()) {
		let six = f == '-6', gw = six ? o.gw6 : o.gw4;
		run('sh', '-c', `ip ${f} route add unreachable default metric 9000 table ${VIA_TABLE}`);
		if (!six || o.v6)
			ok = run('sh', '-c', `ip ${f} route add default ${gw ? 'via ' + gw : ''} dev ${o.dev} ${gw ? 'onlink' : ''} metric 10 table ${VIA_TABLE}`) == 0 && ok;
		rule_add(f, VIA_CHECK, CHECK_PREF);
	}
	return (!length(macs) || !length(devices) || via_devices(o.dev, devices, macs)) && ok;
};

// Пускать ли трафик через этот выход
export function via_use(on) {
	for (let f in families()) {
		rule_del(f, VIA_PREF);
		if (on)
			rule_add(f, VIA, VIA_PREF);
	}
};

// Следующий порт сервера WireGuard или AmneziaWG, настройки сети не меняются. -> порт или null
export function next_port(tool, dev, ports) {
	let m = match(trim(output(`${tool} show ${dev} endpoints 2>/dev/null`) ?? ''), /^([A-Za-z0-9+\/=]{44})\t([^\t\n]+):([0-9]+)$/s);
	if (!m || !length(ports))
		return null;
	let port = ports[(index(ports, +m[3]) + 1) % length(ports)];
	return port != +m[3] && run(tool, 'set', dev, 'peer', m[1], 'endpoint', m[2] + ':' + port) == 0 ? port : null;
};

// Интерфейс перезапустили: он тот же, а маршрут через него ядро удалило
export function via_check(on, dev, macs) {
	if (!has_route(VIA_TABLE, dev) || length(macs) && run('sh', '-c', 'nft list chain inet via_aproxy-roof lan >/dev/null 2>&1') != 0)
		return false;
	for (let f in families())
		if (index(output(`ip ${f} route show table ${VIA_TABLE} 2>/dev/null`) ?? '', 'unreachable') < 0 ||
		    length(split(output(`ip ${f} rule show`) ?? '', `lookup ${VIA_TABLE}`)) != (on ? 3 : 2))
			return false;
	return true;
};

export function flush_dns() {
	run('sh', '-c', 'killall -q -HUP dnsmasq');
};
