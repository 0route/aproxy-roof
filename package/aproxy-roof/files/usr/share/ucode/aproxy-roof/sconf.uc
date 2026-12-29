// Готовый конфиг Xray (xconf.build, test_config) -> конфиг sing-box-extended.
// Что sing-box не умеет, пропускается: сервер или одно условие правила.
'use strict';

import { is_proxy } from 'aproxy-roof.xconf';

const list = (v) => v == null ? [] : type(v) == 'array' ? v : [ v ];
const is_ip = (s) => iptoarr(s) != null;
const range = (v) => type(v) == 'object' ? `${v.from}-${v.to}` : '' + v;

const XHTTP = {
	noSSEHeader: 'no_sse_header', noGRPCHeader: 'no_grpc_header', xPaddingBytes: 'x_padding_bytes', scMaxBufferedPosts: 'sc_max_buffered_posts',
	scMaxEachPostBytes: 'sc_max_each_post_bytes', scMinPostsIntervalMs: 'sc_min_posts_interval_ms', scStreamUpServerSecs: 'sc_stream_up_server_secs',
	uplinkHTTPMethod: 'uplink_http_method', headers: 'headers', xPaddingObfsMode: 'x_padding_obfs_mode', xPaddingKey: 'x_padding_key',
	xPaddingHeader: 'x_padding_header', xPaddingPlacement: 'x_padding_placement', xPaddingMethod: 'x_padding_method',
	sessionPlacement: 'session_placement', sessionKey: 'session_key', sessionIDPlacement: 'session_placement', sessionIDKey: 'session_key',
	sessionIDTable: 'session_id_table', sessionIDLength: 'session_id_length', seqPlacement: 'seq_placement', seqKey: 'seq_key',
	uplinkDataPlacement: 'uplink_data_placement', uplinkDataKey: 'uplink_data_key', uplinkChunkSize: 'uplink_chunk_size'
};
const XRANGE = [ 'xPaddingBytes', 'scMaxEachPostBytes', 'scMinPostsIntervalMs', 'scStreamUpServerSecs', 'uplinkChunkSize', 'sessionIDLength' ];
const XMUX = { maxConcurrency: 'max_concurrency', maxConnections: 'max_connections', cMaxReuseTimes: 'c_max_reuse_times',
	hMaxRequestTimes: 'h_max_request_times', hMaxReusableSecs: 'h_max_reusable_secs' };

// null: настройку нельзя перевести
function tls(ss) {
	let kind = lc(ss.security ?? 'none');
	if (kind in [ 'none', '' ])
		return {};
	let s = (kind == 'reality' ? ss.realitySettings : ss.tlsSettings) ?? {};
	// Без сверки отпечатка соединение было бы слабее, чем просит подписка
	if (!(kind in [ 'tls', 'reality' ]) || s.pinnedPeerCertSha256 || s.verifyPeerCertByName || s.echConfigList)
		return null;
	let t = { enabled: true };
	if (s.serverName)
		t.server_name = s.serverName;
	if (length(list(s.alpn)))
		t.alpn = type(s.alpn) == 'string' ? split(s.alpn, ',') : s.alpn;
	if (s.allowInsecure)
		t.insecure = true;
	if (s.fingerprint && s.fingerprint != 'unsafe')
		t.utls = { enabled: true, fingerprint: s.fingerprint };
	if (kind == 'reality') {
		t.utls ??= { enabled: true, fingerprint: 'chrome' };
		// Серверы на новых Xray принимают Reality только с этим ключом
		t.reality = { enabled: true, public_key: s.publicKey ?? s.password, short_id: s.shortId ?? '', support_x25519mlkem768: true };
	}
	return { tls: t };
}

function xhttp(s) {
	let x = { ...s, ...(s.extra ?? {}) }, out = { type: 'xhttp', mode: s.mode || 'auto', path: s.path || '/' };
	if (x.downloadSettings)
		return null;
	if (s.host)
		out.host = s.host;
	for (let k, name in XHTTP)
		if (x[k] != null && x[k] !== '')
			out[name] = k in XRANGE ? range(x[k]) : x[k];
	if (x.xmux) {
		out.xmux = {};
		for (let k, name in XMUX)
			if (x.xmux[k] != null)
				out.xmux[name] = range(x.xmux[k]);
		if (x.xmux.hKeepAlivePeriod)
			out.xmux.h_keep_alive_period = x.xmux.hKeepAlivePeriod;
	}
	return out;
}

function transport(ss) {
	let s;
	switch (lc(ss.network ?? ss.method ?? 'raw')) {
	case 'raw': case 'tcp':
		return (ss.rawSettings ?? ss.tcpSettings)?.header?.type in [ null, 'none' ] ? {} : null;
	case 'ws': case 'websocket':
		s = ss.wsSettings ?? {};
		let host = s.host ?? s.headers?.Host;
		return { transport: { type: 'ws', path: s.path || '/', headers: { ...(s.headers ?? {}), ...(host ? { Host: host } : {}) } } };
	case 'grpc':
		return { transport: { type: 'grpc', service_name: ss.grpcSettings?.serviceName ?? '' } };
	case 'httpupgrade':
		s = ss.httpupgradeSettings ?? {};
		return { transport: { type: 'httpupgrade', path: s.path || '/', host: s.host ?? '', headers: s.headers ?? {} } };
	case 'xhttp': case 'splithttp':
		s = xhttp(ss.xhttpSettings ?? ss.splithttpSettings ?? {});
		return s ? { transport: s } : null;
	}
	return null;
}

function hysteria(ss, out) {
	let h = ss.hysteriaSettings ?? {}, mask = ss.finalmask ?? {};
	if ((h.version ?? 2) != 2)
		return null;
	out = { ...out, type: 'hysteria2', password: h.auth ?? '' };
	for (let m in list(mask.udp)) {
		let s = m?.settings ?? {};
		if (m?.type == 'salamander')
			out.obfs = { type: 'salamander', password: s.password ?? '' };
		else if (m?.type == 'udphop' && s.remotePorts != null && !length(list(s.remoteIPs))) {
			out.server_ports = map(split('' + s.remotePorts, ','), (p) => index(p, '-') < 0 ? `${p}:${p}` : replace(p, '-', ':'));
			delete out.server_port;
			// В других режимах порт выбирается один раз на соединение
			let every = match(range(s.interval ?? ''), /^([0-9]+)(-([0-9]+))?$/);
			out.hop_interval = lc(s.mode ?? '') == 'intervalremote' && every ? every[1] + 's' : '8760h';
			if (every?.[3] && out.hop_interval != '8760h')
				out.hop_interval_max = every[3] + 's';
		} else
			return null;
	}
	return out;
}

// resolver: сервер DNS для имени
function proxy(o, resolver) {
	let s = o.settings ?? {}, ss = o.streamSettings ?? {}, p = o.protocol;
	let v = list(s.vnext)[0] ?? list(s.servers)[0] ?? s, u = list(v.users)[0] ?? v;
	let out = { type: p, tag: o.tag, server: v.address, server_port: int(v.port), routing_mark: ss.sockopt?.mark };
	if (type(v.address) != 'string' || !(out.server_port > 0))
		return null;
	if (!is_ip(v.address))
		out.domain_resolver = resolver(v.address);
	let via = ss.sockopt?.dialerProxy ?? o.proxySettings?.tag;
	if (via)
		out.detour = via;
	let sec = tls(ss);
	if (!sec)
		return null;
	if (p in [ 'hysteria', 'hysteria2' ]) {
		out = hysteria(ss, out);
		return out ? { ...out, tls: { enabled: true, ...(sec.tls ?? {}), utls: { enabled: false } } } : null;
	}
	let tr = transport(ss);
	if (!tr || length(list(ss.finalmask?.tcp)) || length(list(ss.finalmask?.udp)))
		return null;
	out = { ...out, ...sec, ...tr };
	switch (p) {
	case 'vless':
		out = { ...out, uuid: u.id, packet_encoding: 'xudp' };
		if (u.flow)
			out.flow = replace(u.flow, /-udp443$/, '');
		if (u.encryption && u.encryption != 'none')
			out.encryption = u.encryption;
		return out;
	case 'vmess':
		return { ...out, uuid: u.id, security: u.security ?? 'auto', packet_encoding: 'xudp' };
	case 'trojan':
		return { ...out, password: v.password };
	case 'shadowsocks':
		return length(tr) || length(sec) ? null : { ...out, method: v.method, password: v.password };
	case 'socks': case 'http':
		return { ...out, ...(u.user ? { username: u.user, password: u.pass } : {}) };
	}
	return null;
}

function add(o, k, v) {
	push(o[k] ??= [], v);
}

// Условия Xray одного вида соединяются по «или», как и в sing-box
function domains(items, set) {
	let out = {};
	for (let d in list(items)) {
		let m = match(d, /^([a-z]+):(.+)$/s);
		switch (m?.[1]) {
		case 'domain': add(out, 'domain_suffix', m[2]); break;
		case 'full': add(out, 'domain', m[2]); break;
		case 'regexp': add(out, 'domain_regex', m[2]); break;
		case 'keyword': add(out, 'domain_keyword', m[2]); break;
		case 'geosite': case 'ext': add(out, 'rule_set', set(m[1] == 'ext' ? m[2] : 'geosite.dat:' + m[2])); break;
		case null: add(out, 'domain_keyword', d); break;
		}
	}
	return out;
}

function ips(items, set) {
	let out = {};
	for (let d in list(items)) {
		let m = match(d, /^(geoip|ext):(.+)$/s);
		if (d == 'geoip:private')
			out.ip_is_private = true;
		else if (m)
			add(out, 'rule_set', set(m[1] == 'ext' ? m[2] : 'geoip.dat:' + m[2]));
		else if (iptoarr(split(d, '/')[0]))
			add(out, 'ip_cidr', d);
	}
	return out;
}

function ports(v, k) {
	let out = {};
	for (let p in split('' + v, ','))
		index(p, '-') < 0 ? add(out, k, int(p)) : add(out, k + '_range', replace(p, '-', ':'));
	return out;
}

// -> правило без действия, null: такого правила в sing-box нет
function condition(r, set) {
	let base = {}, parts = [];
	for (let k in [ 'user', 'attrs', 'vlessRoute', 'localIP', 'process' ])
		if (r[k] != null)
			return null;
	if (r.inboundTag != null)
		base.inbound = list(r.inboundTag);
	if (r.network != null && length(split(r.network, ',')) == 1)
		base.network = [ r.network ];
	if (r.protocol != null)
		base.protocol = list(r.protocol);
	if (r.port != null)
		base = { ...base, ...ports(r.port, 'port') };
	if (r.sourcePort != null)
		base = { ...base, ...ports(r.sourcePort, 'source_port') };
	for (let ip in list(r.source ?? r.sourceIP))
		if (iptoarr(split(ip, '/')[0]))
			add(base, 'source_ip_cidr', ip);
	for (let x in [ [ r.domain ?? r.domains, domains ], [ r.ip, ips ] ]) {
		if (x[0] == null)
			continue;
		// «geoip:!ru» то же, что «!geoip:ru»
		let all = map(list(x[0]), (d) => replace(d, /^(geoip|ext:[^:]+):!/, '!$1:'));
		let not = filter(all, (d) => substr(d, 0, 1) == '!'), yes = filter(all, (d) => substr(d, 0, 1) != '!');
		let c = x[1](yes, set);
		if (length(c))
			push(parts, c);
		if (length(not))
			push(parts, { ...x[1](map(not, (d) => substr(d, 1)), set), invert: true });
		// Условие было, но ни одна его часть не годится
		if (!length(c) && !length(not))
			return null;
	}
	if (length(parts) == 1 && !parts[0].invert)
		return { ...base, ...parts[0] };
	if (!length(parts))
		return base;
	return { type: 'logical', mode: 'and', rules: [ ...(length(base) ? [ base ] : []), ...parts ] };
}

// o: { hosts, resolvers, ipv6, probe, strict: сервер, который не перевёлся, не подменять другим }
// set("файл:раздел") -> имя набора, сами наборы добавляет вызывающий
export function convert(c, o, set) {
	let outbounds = [], kinds = {}, boot = length(o.resolvers) ? 'boot' : 'boot-vpn';
	let named = (h) => o.hosts?.[h] ? 'hosts' : boot;
	let strategy = o.ipv6 ? 'prefer_ipv4' : 'ipv4_only';

	for (let x in c.outbounds) {
		if (kinds[x.tag])
			continue;
		if (x.protocol == 'blackhole' || x.protocol == 'dns')
			kinds[x.tag] = x.protocol;
		else if (x.protocol == 'freedom') {
			kinds[x.tag] = 'out';
			push(outbounds, { type: 'direct', tag: x.tag, domain_resolver: { server: boot, strategy },
				...(x.streamSettings?.sockopt?.mark ? { routing_mark: x.streamSettings.sockopt.mark } : {}) });
		} else if (is_proxy(x)) {
			let p = proxy(x, (h) => ({ server: named(h), strategy }));
			if (p) {
				kinds[x.tag] = 'proxy';
				push(outbounds, p);
			} else if (o.strict)
				kinds[x.tag] = 'blackhole';
		}
	}
	// Цепочка через прямой выход не имеет смысла, а сервер за потерянным выходом не заработает
	for (let p in outbounds)
		if (p.detour && kinds[p.detour] == 'out')
			delete p.detour;
	outbounds = filter(outbounds, (p) => !p.detour || kinds[p.detour] == 'proxy');
	let tags = map(filter(outbounds, (p) => p.type != 'direct'), (p) => p.tag);
	if (!length(tags))
		return null;
	for (let b in list(c.routing?.balancers)) {
		let mine = filter(tags, (t) => length(filter(list(b.selector), (s) => index(t, s) == 0)));
		if (!length(mine))
			continue;
		// Первым идёт запасной: им пользуются, пока отклик не измерен
		mine = [ ...filter(mine, (t) => t == b.fallbackTag), ...filter(mine, (t) => t != b.fallbackTag) ];
		push(outbounds, { type: 'urltest', tag: 'auto:' + b.tag, outbounds: mine, url: o.probe, interval: '1m', tolerance: 50 });
		kinds['auto:' + b.tag] = 'proxy';
	}
	let target = (r) => {
		let t = r.balancerTag ? 'auto:' + r.balancerTag : r.outboundTag;
		// Выбранного сервера нет среди годных: берём первый годный
		return kinds[t] ? t : length(filter(c.outbounds, (x) => x.tag == t && is_proxy(x))) || r.balancerTag ? tags[0] : null;
	};

	let rules = [ { inbound: [ 'aproxy-roof-lan4', 'aproxy-roof-lan6' ], action: 'sniff' } ], final = null, known = map(c.inbounds, (i) => i.tag);
	let detours = {};
	for (let r in list(c.routing?.rules)) {
		let t = target(r);
		if (!t)
			continue;
		// Правила для запросов DNS самого ядра: в sing-box выход указан у сервера DNS
		if (r.inboundTag != null) {
			for (let i in list(r.inboundTag))
				if (!(i in known))
					detours[i] ??= t;
			r = { ...r, inboundTag: filter(list(r.inboundTag), (i) => i in known) };
			if (!length(r.inboundTag))
				continue;
		}
		let q = condition(r, set);
		if (!q)
			continue;
		let act = kinds[t] == 'blackhole' ? { action: 'reject' } : kinds[t] == 'dns' ? { action: 'hijack-dns' } : { outbound: t };
		if (!length(q)) {
			// Правило без условий, дальше ничего не сработает
			if (act.outbound)
				final = act.outbound;
			else
				push(rules, { network: [ 'tcp', 'udp' ], ...act });
			break;
		}
		push(rules, { ...q, ...act });
	}
	final ??= kinds[c.outbounds[0].tag] in [ 'out', 'proxy' ] ? c.outbounds[0].tag : tags[0];

	let dns = c.dns ?? {}, servers = [], asks = [], main;
	let away = (t) => t && t != 'aproxy-roof-wan' ? { detour: t } : {};
	let hosts = {};
	for (let h, a in { ...(dns.hosts ?? {}), ...(o.hosts ?? {}) }) {
		a = filter(list(a), (x) => type(x) == 'string' && is_ip(x));
		if (length(a) && !match(h, /^(domain|geosite|regexp|keyword|ext):/))
			hosts[replace(h, /^full:/, '')] = a;
	}
	push(servers, { type: 'hosts', tag: 'hosts', path: [], predefined: hosts });
	push(servers, length(o.resolvers) ? { type: 'udp', tag: 'boot', server: o.resolvers[0] }
		: { type: 'tcp', tag: 'boot-vpn', server: '1.1.1.1', detour: tags[0] });
	if (length(hosts))
		push(asks, { domain: keys(hosts), server: 'hosts' });
	push(asks, { query_type: [ 'HTTPS', 'SVCB' ], action: 'predefined', rcode: 'NOERROR' });
	if (!o.ipv6)
		push(asks, { query_type: [ 'AAAA' ], action: 'predefined', rcode: 'NOERROR' });
	for (let i, s in list(dns.servers)) {
		s = type(s) == 'object' ? s : { address: s };
		let m = match(s.address ?? '', /^(([a-z0-9]+)(\+local)?:\/\/)?(\[[0-9a-fA-F:]+\]|[^\/:]+|[0-9a-fA-F:]+)(:([0-9]+))?(\/.*)?$/s);
		let kind = { '': 'udp', udp: 'udp', tcp: 'tcp', tls: 'tls', https: 'https', h2c: 'https', quic: 'quic', h3: 'h3' }[m?.[2] ?? ''];
		if (!kind)
			continue;
		let host = replace(m[4], /[\[\]]/g, ''), port = int(m[6] ?? s.port ?? 0), tag = 'dns' + i;
		push(servers, { type: kind, tag, server: host, ...(port ? { server_port: port } : {}), ...(kind in [ 'https', 'h3' ] && m[7] ? { path: m[7] } : {}),
			...(is_ip(host) ? {} : { domain_resolver: { server: named(host), strategy } }),
			...away(m[3] ? 'aproxy-roof-direct' : detours[s.tag ?? dns.tag ?? ''] ?? final) });
		if (length(s.domains)) {
			let q = domains(s.domains, set);
			if (length(q))
				push(asks, { ...q, server: tag });
		}
		if (!length(s.domains) && !s.skipFallback)
			main ??= tag;
	}
	main ??= boot;

	let inbounds = [];
	for (let i in c.inbounds) {
		let x = { type: i.protocol, tag: i.tag, listen: i.listen, listen_port: i.port };
		if (i.protocol == 'tunnel')
			x.type = { tproxy: 'tproxy', redirect: 'redirect' }[i.streamSettings?.sockopt?.tproxy ?? ''] ?? 'direct';
		push(inbounds, x);
	}
	return {
		log: { level: { warning: 'warn', none: 'fatal' }[c.log?.loglevel ?? 'warning'] ?? c.log.loglevel, timestamp: false },
		dns: { servers, rules: asks, final: main, strategy },
		inbounds, outbounds,
		route: { rules, final, default_domain_resolver: { server: boot, strategy } }
	};
};
