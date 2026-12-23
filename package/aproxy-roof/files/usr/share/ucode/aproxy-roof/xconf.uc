// Конфиг из подписки -> конфиг для роутера. Правила, DNS и автовыбор сохраняются,
// входы заменяются. Без файлов и сети.
'use strict';

import { full } from 'aproxy-roof.util';

export const PORT_TPROXY = 17801, PORT_DNS = 17853, PORT_PROBE = 17880, PORT_TEST = 17900;

// Белые списки: виды выходов и их параметры. Регистр имён Xray не различает.
const SERVICE = [ 'freedom', 'blackhole', 'dns', 'loopback' ];
const PROXY = [ 'vless', 'vmess', 'trojan', 'shadowsocks', 'hysteria', 'hysteria2', 'socks', 'http', 'wireguard' ];
const ALIAS = { direct: 'freedom', block: 'blackhole' };
const PARTS = [ 'tag', 'protocol', 'settings', 'streamSettings', 'mux', 'proxySettings', 'targetStrategy' ];
// reverse: доступ в домашнюю сеть. certificates, masterKeyLog: файлы роутера.
// mark, interface, tproxy, customSockopt: маршруты роутера.
const DROP = [ 'reverse', 'certificates', 'masterkeylog', 'mark', 'interface', 'tproxy', 'customsockopt' ];
const MAX_CONFIGS = 200;

function protocol(o) {
	let p = type(o?.protocol) == 'string' ? lc(o.protocol) : null;
	return ALIAS[p] ?? p;
}

// Только ASCII: Go считает «maſterKeyLog» и «masterKeyLog» одним ключом
function strip(v) {
	if (type(v) == 'array')
		return map(v, strip);
	if (type(v) != 'object')
		return v;
	let out = {};
	for (let k, x in v)
		if (full(k, /^[ -~]*$/s) && !(lc(k) in DROP))
			out[k] = strip(x);
	return out;
}

function clean(c) {
	let outbounds = [];
	for (let i, o in c.outbounds) {
		let p = protocol(o);
		if (!(p in SERVICE) && !(p in PROXY))
			continue;
		let x = {};
		for (let k in PARTS)
			if (o[k] != null)
				x[k] = strip(o[k]);
		push(outbounds, { ...x, protocol: p, tag: x.tag ?? 'aproxy-roof-out-' + i });
	}
	return { ...c, outbounds };
}

function is_ip(s) {
	return iptoarr(s) != null;
}

export function is_proxy(o) {
	return protocol(o) in PROXY;
};

// Адреса серверов, старая (vnext, servers) и новая запись.
function addresses(o) {
	let s = o.settings ?? {}, out = [];
	for (let a in [ s.address, ...map(type(s.vnext) == 'array' ? s.vnext : [], (v) => v?.address), ...map(type(s.servers) == 'array' ? s.servers : [], (v) => v?.address) ])
		if (type(a) == 'string' && length(a))
			push(out, a);
	return out;
}

// Имя сервера DNS поверх HTTPS/TLS/QUIC
function dns_host(server) {
	let a = type(server) == 'object' ? server.address : server;
	let m = type(a) == 'string' ? match(a, /^[a-z0-9+]+:\/\/([A-Za-z0-9._-]+)/s) : null;
	return m && !is_ip(m[1]) ? m[1] : null;
}

function uniq_list(list) {
	return uniq(filter(list, (x) => x != null));
}

// Заглушка панели: адрес 0.0.0.0 или 127.0.0.1
function real(o) {
	return is_proxy(o) && length(filter(addresses(o), (a) => !match(a, /^(0\.|127\.|::1?$|localhost$)/)));
}

// Годные конфиги подписки, первый обычно автовыбор.
function usable(doc) {
	return filter(type(doc) == 'array' ? slice(doc, 0, MAX_CONFIGS) : [ doc ],
		(c) => type(c) == 'object' && type(c.outbounds) == 'array' && length(filter(c.outbounds, real)));
}

function title(c, i) {
	return type(c.remarks) == 'string' && length(trim(c.remarks)) ? trim(c.remarks) : 'Сервер ' + (i + 1);
}

// Счётчик трафика в имени («0/10 Гб») не учитываем.
export function same(a, b) {
	let key = (n) => replace(n, /[0-9.,]+ *([KMGTkmgt]?i?[Bb]|(К|М|Г|Т)?(Б|б))? *\/ *[0-9.,]+/g, '#');
	return key(a) == key(b);
};

// Номер в списке или -1. Сначала точное совпадение: «DE 1/2» и «DE 2/2» разные серверы.
export function find(list, name) {
	let i = index(list, name);
	if (name == null || i >= 0)
		return name == null ? -1 : i;
	let like = [];
	for (let n, x in list)
		if (same(x, name))
			push(like, n);
	return length(like) == 1 ? like[0] : -1;
};

// Конфиг по имени, иначе первый.
export function pick(doc, name) {
	let list = usable(doc);
	let i = find(map(list, title), name);
	return list[i < 0 ? 0 : i] ? clean(list[i < 0 ? 0 : i]) : null;
};

// Для страницы: { name, kind, auto }
export function servers(doc) {
	let seen = {}, out = [];
	for (let i, c in usable(doc)) {
		let name = title(c, i), o = filter(c.outbounds, real)[0], ss = o.streamSettings ?? {}, p = protocol(o);
		if (seen[name])
			continue;
		seen[name] = true;
		push(out, { name, auto: length(c.routing?.balancers ?? []) > 0,
			kind: p in [ 'hysteria', 'hysteria2' ] ? 'Hysteria2' : ss.network in [ 'xhttp', 'splithttp' ] ? 'XHTTP'
				: ss.security == 'reality' ? 'Reality' : p == 'vless' ? 'VLESS' : uc(substr(p, 0, 1)) + substr(p, 1) });
	}
	return out;
};

// Для проверки: HTTP-вход на каждый сервер, порты от PORT_TEST в порядке names.
export function test_names(doc, list) {
	let out = [];
	for (let n in list)
		push(out, ...filter(addresses(filter(pick(doc, n).outbounds, real)[0]), (a) => !is_ip(a)));
	return uniq(out);
};

export function test_config(doc, list, hosts, ipv6) {
	let c = { log: { loglevel: 'none', access: 'none' }, dns: { hosts, servers: [ '1.1.1.1' ], queryStrategy: ipv6 ? 'UseIP' : 'UseIPv4' },
		inbounds: [], outbounds: [], routing: { rules: [] } };
	for (let i, n in list) {
		let o = filter(pick(doc, n).outbounds, real)[0], ss = { ...(o.streamSettings ?? {}) };
		ss.sockopt = { ...(ss.sockopt ?? {}), domainStrategy: ipv6 ? 'UseIPv4v6' : 'UseIPv4' };
		delete ss.sockopt.dialerProxy;
		push(c.inbounds, { tag: 'in' + i, listen: '127.0.0.1', port: PORT_TEST + i, protocol: 'http' });
		push(c.outbounds, { ...o, tag: 'out' + i, streamSettings: ss });
		push(c.routing.rules, { type: 'field', inboundTag: [ 'in' + i ], outboundTag: 'out' + i });
	}
	return c;
};

// Имена, адреса которых нужны до запуска Xray.
export function names(doc) {
	let c = pick(doc), out = [];
	for (let o in filter(c?.outbounds ?? [], is_proxy))
		push(out, ...filter(addresses(o), (a) => !is_ip(a)));
	push(out, ...map(c?.dns?.servers ?? [], dns_host));
	return uniq_list(out);
};

// Адреса и порты серверов VPN, идут мимо туннеля (на телефоне может быть свой VPN).
// С портом, чтобы лишний адрес в ответе DNS не вывел из туннеля остальной трафик.
export function endpoints(doc, hosts) {
	let out = [];
	for (let o in filter(pick(doc)?.outbounds ?? [], is_proxy)) {
		let s = o.settings ?? {};
		for (let v in [ s, ...(type(s.vnext) == 'array' ? s.vnext : []), ...(type(s.servers) == 'array' ? s.servers : []) ]) {
			let port = int(v?.port);
			if (type(v?.address) != 'string' || !(port > 0 && port < 65536) || port == 53)
				continue;
			for (let a in is_ip(v.address) ? [ v.address ] : hosts[v.address] ?? [])
				push(out, `${arrtoip(iptoarr(a))} . ${port}`);
		}
	}
	return slice(uniq(out), 0, 256);
};

// o: { hosts: {имя: [ip]}, resolvers: [ip], ipv6, no6: нет даже ::1, domains: ['aproxy.net'] }
export function build(doc, o) {
	let c = pick(doc);
	if (!c)
		return null;

	let proxies = filter(c.outbounds, is_proxy);
	let outbounds = [];
	for (let x in c.outbounds) {
		// Через DNS самого Xray: dnsmasq спросил бы снова Xray.
		let named = is_proxy(x) ? length(filter(addresses(x), (a) => !is_ip(a))) : x.protocol == 'freedom';
		if (named) {
			let ss = { ...(x.streamSettings ?? {}) };
			let so = { ...(ss.sockopt ?? {}) };
			if ((so.domainStrategy ?? 'AsIs') == 'AsIs' && (x.settings?.domainStrategy ?? 'AsIs') == 'AsIs')
				so.domainStrategy = o.ipv6 ? 'UseIPv4v6' : 'UseIPv4';
			ss.sockopt = so;
			x.streamSettings = ss;
		}
		push(outbounds, x);
	}

	let routing = { ...(c.routing ?? {}) };
	let rules = [];
	let old = uniq_list(map(c.inbounds ?? [], (i) => i?.tag));
	let lan = [ 'aproxy-roof-lan4', 'aproxy-roof-lan6' ];
	for (let r in type(routing.rules) == 'array' ? routing.rules : []) {
		if (type(r) != 'object' || c.api?.tag != null && r.outboundTag == c.api.tag)
			continue;
		// Правила прежних входов (socks, http) применяем ко всему трафику.
		if (r.inboundTag != null) {
			let tags = type(r.inboundTag) == 'array' ? r.inboundTag : [ r.inboundTag ];
			if (length(filter(tags, (t) => t in old)))
				r = { ...r, inboundTag: [ ...filter(tags, (t) => !(t in old)), ...lan ] };
		}
		push(rules, r);
	}

	// Выход для VPN: автовыбор или первый сервер.
	let balancer = filter(rules, (r) => r.balancerTag)[0]?.balancerTag ?? routing.balancers?.[0]?.tag;
	let vpn = balancer ? { balancerTag: balancer }
		: { outboundTag: filter(outbounds, is_proxy)[0].tag };

	routing.rules = [
		{ type: 'field', inboundTag: [ 'aproxy-roof-probe' ], ...vpn },
		{ type: 'field', inboundTag: [ 'aproxy-roof-dns' ], outboundTag: 'aproxy-roof-dns-out' },
		{ type: 'field', inboundTag: lan, port: '53', outboundTag: 'aproxy-roof-dns-out' },
		{ type: 'field', inboundTag: lan, domain: map(o.domains, (d) => 'full:' + d), outboundTag: 'aproxy-roof-direct' },
		...(length(o.resolvers) ? [ { type: 'field', inboundTag: [ 'aproxy-roof-resolver' ], outboundTag: 'aproxy-roof-direct' } ] : []),
		...rules
	];

	push(outbounds,
		{ tag: 'aproxy-roof-direct', protocol: 'freedom',
		  streamSettings: { sockopt: { domainStrategy: o.ipv6 ? 'UseIPv4v6' : 'UseIPv4' } } },
		// A и AAAA решает DNS из подписки, остальные типы идут через сервер.
		{ tag: 'aproxy-roof-dns-out', protocol: 'dns',
		  settings: {
			rewriteNetwork: 'tcp', rewriteAddress: '1.1.1.1', rewritePort: 53,
			rules: [ { action: 'hijack', qType: '1,28' }, { action: 'direct', qType: '12,15,16,33,35' }, { action: 'return', rCode: 0 } ]
		  },
		  streamSettings: { sockopt: { dialerProxy: filter(outbounds, is_proxy)[0].tag } } });

	let dns = { ...(c.dns ?? { servers: [ '1.1.1.1' ] }) };
	dns.hosts = { ...(dns.hosts ?? {}), ...(o.hosts ?? {}) };
	if (!o.ipv6)
		dns.queryStrategy = 'UseIPv4';
	// localhost заменяем на DNS провайдера, иначе запрос вернётся в Xray.
	let servers = [];
	for (let s in dns.servers ?? []) {
		let a = type(s) == 'object' ? s.address : s;
		if (a != 'localhost') {
			push(servers, s);
			continue;
		}
		for (let r in slice(o.resolvers ?? [], 0, 2))
			push(servers, { ...(type(s) == 'object' ? s : {}), address: r, tag: 'aproxy-roof-resolver' });
	}
	dns.servers = servers;

	let sniff = { enabled: true, destOverride: [ 'http', 'tls', 'quic' ] };
	let inbound = (tag, listen) => ({
		tag, listen, port: PORT_TPROXY, protocol: 'tunnel',
		settings: { allowedNetwork: 'tcp,udp', followRedirect: true },
		sniffing: sniff, streamSettings: { sockopt: { tproxy: 'tproxy' } }
	});
	let dnsin = (tag, listen) => ({
		tag: 'aproxy-roof-dns', listen, port: PORT_DNS, protocol: 'tunnel',
		settings: { allowedNetwork: 'tcp,udp', rewriteAddress: '1.1.1.1', rewritePort: 53 }
	});
	let d4 = dnsin('', '127.0.0.1'), d6 = dnsin('', '::1');
	d6.tag = 'aproxy-roof-dns6';
	push(routing.rules[1].inboundTag, 'aproxy-roof-dns6');

	let out = {
		log: { loglevel: 'error', access: 'none', dnsLog: false },
		dns, routing, outbounds,
		inbounds: [
			inbound('aproxy-roof-lan4', '127.0.0.1'), d4, ...(o.no6 ? [] : [ inbound('aproxy-roof-lan6', '::1'), d6 ]),
			// проверки связи
			{ tag: 'aproxy-roof-probe', listen: '127.0.0.1', port: PORT_PROBE, protocol: 'http' }
		]
	};
	// Остальное из подписки (входы, api, пути к файлам) не берём.
	for (let k in [ 'policy', 'observatory', 'burstObservatory' ])
		if (c[k] != null)
			out[k] = c[k];
	return out;
};

// Адрес проверки связи, тот же, что у автовыбора.
export function probe_url(doc) {
	let c = pick(doc);
	let u = c?.burstObservatory?.pingConfig?.destination ?? c?.observatory?.probeURL ?? c?.observatory?.probeUrl;
	return full(u, /^http:\/\/[A-Za-z0-9][A-Za-z0-9.-]*\/[A-Za-z0-9._~%?=&\/+-]*$/s) ? u : 'http://www.gstatic.com/generate_204';
};
