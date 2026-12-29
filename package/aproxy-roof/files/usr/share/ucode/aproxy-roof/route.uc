// Через что пойдёт сайт: разбор правил рабочего конфига в том же порядке, что у ядра.
'use strict';

import { has_domain, has_ip, cidr } from 'aproxy-roof.geo';

const list = (v) => v == null ? [] : type(v) == 'array' ? v : [ v ];

// Забирает из конфига то, что нужно для ответа, и убирает метки правил: повторы Xray не принимает
export function summary(c) {
	let kinds = {};
	for (let o in c.outbounds)
		kinds[o.tag] = o.tag == 'aproxy-roof-wan' ? 'provider' : o.tag == 'aproxy-roof-spare' ? 'spare' : o.protocol == 'freedom' ? 'direct' : o.protocol == 'blackhole' ? 'block' : 'vpn';
	let rules = c.routing.rules;
	c.routing.rules = map(rules, (r) => { r = { ...r }; delete r.ruleTag; return r; });
	return { rules: filter(rules, (r) => r.inboundTag == null || 'aproxy-roof-lan4' in list(r.inboundTag)),
		strategy: c.routing.domainStrategy, kinds, first: kinds[c.outbounds[0].tag] };
};

function in_net(ip, net, bits) {
	if (length(ip) != length(net))
		return false;
	for (let i = 0; bits > 0; i++, bits -= 8) {
		let k = bits >= 8 ? 0 : 8 - bits;
		if ((ip[i] >> k) != (net[i] >> k))
			return false;
	}
	return true;
}

function filter_first(items, ok) {
	for (let i in items)
		if (ok(i))
			return i;
	return null;
}

function has_port(spec, port) {
	for (let p in split(join(',', list(spec)), ',')) {
		let m = match(trim(p), /^([0-9]+)(-([0-9]+))?$/);
		if (m && port >= +m[1] && port <= +(m[3] ?? m[1]))
			return true;
	}
	return false;
}

// Разделы списков, на которые ссылаются правила: { файл: [ разделы ] }
export function sections(s) {
	let out = {};
	for (let r in s.rules)
		for (let d in [ ...list(r.domain), ...list(r.domains), ...list(r.ip) ]) {
			// «!» в начале и перед разделом это отрицание, а внутри имени его часть
			let m = match(d, /^!?(ext:([^:]+)|geosite|geoip):!?(.+)$/s);
			if (m)
				push(out[m[2] ?? m[1] + '.dat'] ??= [], uc(m[3]));
		}
	return out;
};

// load(файл, раздел) -> данные раздела или null
// -> { route, by: 'own' | 'rest' | 'service' | 'sub', name, item }
export function explain(s, host, ips, load) {
	let is_ip = iptoarr(host) != null, parents = {}, nets = map(is_ip ? [ host ] : ips, (a) => iptoarr(a));
	for (let h = is_ip ? '' : host; length(h); h = index(h, '.') < 0 ? '' : substr(h, index(h, '.') + 1))
		parents[h] = true;

	let by_kind = (kind, v) => {
		switch (kind) {
		case 0: return index(host, lc(v)) >= 0;
		case 1: try { return !!match(host, regexp(v)); } catch (e) { return false; }
		case 2: return !!parents[lc(v)];
		case 3: return lc(v) == host;
		}
		return false;
	};
	let section = (item) => {
		let m = match(item, /^(ext:([^:]+)|geosite|geoip):(.+)$/s);
		return load(m[2] ?? m[1] + '.dat', uc(m[3]));
	};
	let domain = (d) => {
		if (is_ip)
			return false;
		let m = match(d, /^([a-z]+):(.+)$/s), kind = { keyword: 0, regexp: 1, domain: 2, full: 3 }[m?.[1] ?? 'keyword'];
		if (kind != null)
			return by_kind(kind, m?.[2] ?? d);
		let data = section(d);
		return data ? has_domain(data, host, parents, by_kind, match(d, /^ext:.*:ALL$/s) != null) : false;
	};
	let address = (d) => {
		if (!length(nets))
			return false;
		let not = substr(d, 0, 1) == '!' || index(d, ':!') > 0, ok = false;
		d = replace(d, /^!|:!/, (x) => x == '!' ? '' : ':');
		let net = cidr(d);
		if (net)
			ok = length(filter(nets, (a) => in_net(a, ...net))) > 0;
		else {
			let data = match(d, /^(ext:[^:]+|geoip):/) ? section(d) : null;
			if (!data)
				return false;
			ok = length(filter(nets, (a) => has_ip(data, a))) > 0;
		}
		return ok != not;
	};

	// Открытие сайта: TCP, порт 443, протокол виден
	let find = (use_ip) => {
		for (let r in s.rules) {
			if (r.source != null || r.sourceIP != null || r.sourcePort != null || r.user != null || r.attrs != null || r.process != null || r.localIP != null || r.localPort != null || r.vlessRoute != null)
				continue;
			if (r.port != null && !has_port(r.port, 443) || r.network != null && index(join(',', list(r.network)), 'tcp') < 0 || r.protocol != null && !('tls' in list(r.protocol)))
				continue;
			let item, domains = [ ...list(r.domain), ...list(r.domains) ], miss = false;
			if (length(domains))
				miss = (item = filter_first(domains, domain)) == null;
			if (!miss && r.ip != null)
				miss = !use_ip || (item = filter_first(list(r.ip), address)) == null;
			if (miss)
				continue;
			let own = r.ruleTag ? match(r.ruleTag, /^own:(.*)$/s) : null;
			return { route: r.balancerTag ? 'vpn' : s.kinds[r.outboundTag] ?? 'vpn', by: own ? 'own' : r.ruleTag ?? 'sub', name: own?.[1], item: own ? item : null };
		}
	};
	return find(is_ip || s.strategy == 'IPOnDemand') ?? (s.strategy == 'IPIfNonMatch' ? find(true) : null) ?? { route: s.first, by: 'sub' };
};
