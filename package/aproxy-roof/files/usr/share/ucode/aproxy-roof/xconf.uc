// Конфиг из подписки -> конфиг для роутера. Правила, DNS и автовыбор сохраняются,
// входы заменяются. Без файлов и сети.
'use strict';

import { full } from 'aproxy-roof.util';

export const PORT_TPROXY = 17801, PORT_DNS = 17853, PORT_PROBE = 17880, PORT_FETCH = 17881, PORT_VIA = 17882, PORT_TEST = 17900;
// Метки соединений: выход прямого маршрута и его проверка
export const VIA = 0x4000000, VIA_CHECK = 0x2000000, SPARE = 0x1000000;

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

// Автовыбор без серверов, имена которых подходят под шаблон. В самом автовыборе имён нет,
// поэтому сверяем настройки соединения. Остаться должен хотя бы один сервер
export function narrow(doc, hit) {
	let c = pick(doc), bad = {}, good = {};
	let key = (o) => sprintf('%J', [ o.protocol, o.settings, o.streamSettings ]);
	if (!c || !length(c.routing?.balancers))
		return c;
	for (let i, x in slice(usable(doc), 1)) {
		let out = hit(title(x, i + 1));
		// Чужой автовыбор может включать и обычные серверы
		if (out || !length(x.routing?.balancers))
			for (let o in filter(clean(x).outbounds, is_proxy))
				(out ? bad : good)[key(o)] = true;
	}
	let gone = {}, stay = [], away = [];
	for (let o in c.outbounds)
		if (is_proxy(o) && bad[key(o)] && !good[key(o)]) {
			gone[o.tag] = 'aproxy-roof-skip:' + o.tag;
			push(away, { ...o, tag: gone[o.tag] });
		} else
			push(stay, o);
	if (!length(away))
		return c;
	let picks = (b) => filter(stay, (o) => is_proxy(o) && length(filter(b.selector ?? [], (s) => index(o.tag, s) == 0)));
	let balancers = c.routing.balancers;
	if (length(filter(balancers, (b) => !length(picks(b)))))
		return c;
	let link = (o) => {
		let next = o.streamSettings?.sockopt?.dialerProxy, via = o.proxySettings?.tag;
		if (gone[next])
			o = { ...o, streamSettings: { ...o.streamSettings, sockopt: { ...o.streamSettings.sockopt, dialerProxy: gone[next] } } };
		return gone[via] ? { ...o, proxySettings: { ...o.proxySettings, tag: gone[via] } } : o;
	};
	return { ...c, outbounds: map([ ...stay, ...away ], link), routing: { ...c.routing,
		balancers: map(balancers, (b) => gone[b.fallbackTag] ? { ...b, fallbackTag: picks(b)[0].tag } : b),
		rules: map(c.routing.rules ?? [], (r) => gone[r?.outboundTag] ? { ...r, outboundTag: gone[r.outboundTag] } : r) } };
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
		ss.sockopt = { ...(ss.sockopt ?? {}), domainStrategy: ipv6 ? 'UseIPv4v6' : 'UseIPv4', mark: VIA };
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

// o: { hosts: {имя: [ip]}, resolvers: [ip], ipv6, no6: нет даже ::1, domains: ['aproxy.net'],
//      own: свои правила из rules.compile, rest: 'sub' | 'vpn' | 'direct', куда остальное
//      fail: 'provider' | 'block' | 'spare', серверы не отвечают, и всё, что шло через VPN, идёт сюда }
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
		if (is_proxy(x) || x.protocol == 'freedom')
			x.streamSettings = { ...(x.streamSettings ?? {}), sockopt: { ...(x.streamSettings?.sockopt ?? {}), mark: VIA } };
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

	let fail = o.fail, own = o.own ?? [], rest = o.rest ?? 'sub', straight = rest in [ 'direct', 'provider' ], dnsins = [ 'aproxy-roof-dns' ];
	let to = { vpn, direct: { outboundTag: 'aproxy-roof-direct' }, provider: { outboundTag: 'aproxy-roof-wan' }, block: { outboundTag: 'aproxy-roof-block' }, spare: { outboundTag: 'aproxy-roof-spare' } };
	let mine = [];
	for (let r in own)
		for (let k in [ 'domain', 'ip' ])
			if (length(r[k]))
				push(mine, { type: 'field', ruleTag: 'own:' + (r.name ?? ''), inboundTag: lan, [k]: r[k], ...to[r.action] });
	if (rest != 'sub')
		rules = [
			{ type: 'field', ruleTag: 'rest', inboundTag: lan, ip: [ 'geoip:private' ], ...to.direct },
			{ type: 'field', ruleTag: 'rest', network: 'tcp,udp', ...to[fail && rest == 'vpn' ? fail : rest] }
		];
	else if (fail) {
		let servers = map(proxies, (p) => p.tag), first = outbounds[0].tag in servers;
		rules = map(rules, (r) => {
			// Запросы DNS самого ядра закрывать незачем: сервер и так не отвечает
			if (!r.balancerTag && !(r.outboundTag in servers) || fail == 'block' && r.inboundTag != null && !(lan[0] in r.inboundTag))
				return r;
			r = { ...r, ...to[fail] };
			delete r.balancerTag;
			return r;
		});
		// Без подходящего правила трафик ушёл бы в первый выход, то есть в сервер
		if (first)
			push(rules, { type: 'field', network: 'tcp,udp', ...to[fail] });
	}
	// Иначе правило по адресу не сработает для сайта, открытого по имени
	if (length(filter(own, (r) => length(r.ip))))
		routing.domainStrategy = 'IPOnDemand';

	routing.rules = [
		...(fail ? [
			{ type: 'field', inboundTag: [ 'aproxy-roof-probe' ], ...vpn },
			// Подписку и списки роутер скачивает напрямую
			{ type: 'field', inboundTag: [ 'aproxy-roof-fetch', 'aproxy-roof-fetch6' ], ...to.direct },
			{ type: 'field', inboundTag: [ 'aproxy-roof-vpn-dns' ], ...(fail == 'block' ? vpn : to[fail]) }
		] : [ { type: 'field', inboundTag: [ 'aproxy-roof-probe', 'aproxy-roof-fetch', 'aproxy-roof-fetch6', 'aproxy-roof-vpn-dns' ], ...vpn } ]),
		{ type: 'field', inboundTag: [ 'aproxy-roof-via' ], outboundTag: 'aproxy-roof-via-out' },
		{ type: 'field', inboundTag: dnsins, outboundTag: 'aproxy-roof-dns-out' },
		{ type: 'field', inboundTag: lan, port: '53', outboundTag: 'aproxy-roof-dns-out' },
		{ type: 'field', ruleTag: 'service', inboundTag: lan, domain: map(o.domains, (d) => 'full:' + d), outboundTag: 'aproxy-roof-direct' },
		...(length(o.resolvers) ? [ { type: 'field', inboundTag: [ 'aproxy-roof-resolver' ], outboundTag: 'aproxy-roof-wan' } ] : []),
		...mine, ...rules
	];

	let free = (tag, mark) => ({ tag, protocol: 'freedom', streamSettings: { sockopt: { domainStrategy: o.ipv6 ? 'UseIPv4v6' : 'UseIPv4', ...(mark ? { mark } : {}) } } });
	push(outbounds,
		// Без метки, то есть мимо прямого маршрута: DNS провайдера и правила «Через провайдера»
		free('aproxy-roof-direct', VIA), free('aproxy-roof-via-out', VIA_CHECK), free('aproxy-roof-wan'), ...(fail == 'spare' ? [ free('aproxy-roof-spare', SPARE) ] : []),
		{ tag: 'aproxy-roof-block', protocol: 'blackhole' },
		// A и AAAA решает DNS из подписки, остальные типы идут через сервер.
		{ tag: 'aproxy-roof-dns-out', protocol: 'dns',
		  settings: {
			rewriteNetwork: 'tcp', rewriteAddress: '1.1.1.1', rewritePort: 53,
			rules: [ { action: 'hijack', qType: '1,28' }, ...(fail ? [] : [ { action: 'direct', qType: '12,15,16,33,35' } ]), { action: 'return', rCode: 0 } ]
		  },
		  ...(fail ? {} : { streamSettings: { sockopt: { dialerProxy: filter(outbounds, is_proxy)[0].tag } } }) });

	let secure = { address: 'tcp://1.1.1.1', tag: 'aproxy-roof-vpn-dns' };
	let dns = { ...(fail && fail != 'block' && rest in [ 'sub', 'vpn' ] ? { servers: [ length(o.resolvers) ? 'localhost' : secure ] }
		: rest == 'vpn' || straight && !length(o.resolvers) ? { servers: [ secure ] }
		: straight ? { servers: [ 'localhost' ] } : c.dns ?? { servers: [ '1.1.1.1' ] }) };
	// Имена прямых сайтов спрашиваем у провайдера, остальных через VPN
	let first = [];
	for (let r in own) {
		let domains = map(r.domain, (d) => d);
		if (!length(domains) || r.action == 'block')
			continue;
		if (r.action == 'vpn')
			push(first, { ...secure, domains, skipFallback: true });
		else if (length(o.resolvers))
			push(first, { address: 'localhost', domains, skipFallback: true });
	}
	dns.servers = [ ...first, ...(dns.servers ?? []) ];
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
	push(dnsins, 'aproxy-roof-dns6');
	let fetch = (tag, listen) => ({ tag, listen, port: PORT_FETCH, protocol: 'tunnel',
		settings: { allowedNetwork: 'tcp', followRedirect: true }, streamSettings: { sockopt: { tproxy: 'redirect' } } });

	let out = {
		log: { loglevel: o.log ?? 'warning', access: 'none', dnsLog: false },
		dns, routing, outbounds,
		inbounds: [
			inbound('aproxy-roof-lan4', '127.0.0.1'), d4, ...(o.no6 ? [] : [ inbound('aproxy-roof-lan6', '::1'), d6 ]),
			// загрузки самого роутера
			fetch('aproxy-roof-fetch', '127.0.0.1'), ...(o.no6 ? [] : [ fetch('aproxy-roof-fetch6', '::1') ]),
			// проверки связи
			{ tag: 'aproxy-roof-probe', listen: '127.0.0.1', port: PORT_PROBE, protocol: 'http' },
			{ tag: 'aproxy-roof-via', listen: '127.0.0.1', port: PORT_VIA, protocol: 'http' }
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
