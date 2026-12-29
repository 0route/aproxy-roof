// Свои правила: проверка и перевод в запись Xray.
//   youtube.com, full:…, keyword:…, 1.2.3.0/24, geosite:раздел, geoip:раздел, список, список:раздел
'use strict';

import { full } from 'aproxy-roof.util';
import { cidr } from 'aproxy-roof.geo';

export const ACTIONS = [ 'vpn', 'direct', 'provider', 'block' ], REST = [ 'sub', 'vpn', 'direct', 'provider' ];
// Куда идёт правило «Через VPN», пока серверы не отвечают. Не задано: как весь остальной трафик VPN
export const FAILS = [ 'direct', 'provider', 'block' ];
const WORDS = [ 'domain', 'full', 'keyword', 'geosite', 'geoip', 'regexp', 'ext', 'http', 'https' ];
// Имя с точкой спутается с сайтом
const NAME = /^[a-z0-9][a-z0-9_-]{0,31}$/s;

export function list_name(s) {
	return full(s, NAME) && !(s in WORDS);
};

export function list_url(s) {
	return full(s, /^https?:\/\/[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?\/[A-Za-z0-9._~%?=&\/+@,-]+$/s) && length(s) <= 1024;
};

// -> { kind: 'domain' | 'ip' | 'geosite' | 'geoip' | 'list', value, code } или null
export function parse_item(s, lists) {
	s = trim(s ?? '');
	if (!length(s) || length(s) > 255)
		return null;
	if (cidr(s))
		return { kind: 'ip', value: s };
	let m = match(s, /^([A-Za-z0-9_-]+):(.+)$/s), word = lc(m?.[1] ?? s), rest = m?.[2];
	if (word in [ 'geosite', 'geoip' ] && rest)
		return full(rest, /^[A-Za-z0-9_!.-]{1,100}$/s) ? { kind: word, value: uc(rest) } : null;
	if (word in lists)
		return !m ? { kind: 'list', value: word } : full(rest, /^[A-Za-z0-9_!.-]{1,100}$/s) ? { kind: 'list', value: word, code: uc(rest) } : null;
	if (word == 'keyword')
		return full(rest, /^[A-Za-z0-9._-]+$/s) ? { kind: 'domain', value: 'keyword:' + lc(rest) } : null;
	if (m && !(word in [ 'domain', 'full' ]))
		return null;
	let host = lc(replace(m ? rest : s, /^\*?\./, ''));
	// .рф и другие имена Xray понимает только в punycode
	if (!full(host, /^[a-z0-9_-]+(\.[a-z0-9_-]+)*$/s) || !m && index(host, '.') < 0)
		return null;
	return { kind: 'domain', value: (word == 'full' && m ? 'full:' : 'domain:') + host };
};

export function file(name, ip) {
	return `roof-${name}.${ip ? 'ip' : 'site'}.dat`;
};

// Серверы не отвечают: правила работают дальше, а то, что шло через VPN, получает запасной путь
export function without_vpn(rules, fail) {
	return map(rules, (r) => r.action == 'vpn' ? { ...r, action: r.on_fail in FAILS ? r.on_fail : fail } : r);
};

// has(файл, раздел): есть ли такой раздел своего списка. Чего нет, пропускаем: одна ошибка не должна отключать VPN
// -> [ { action, domain: [], ip: [] } ]
export function compile(rules, lists, has) {
	let out = [];
	for (let r in rules) {
		let x = { ...(r.name ? { name: r.name } : {}), action: r.action, domain: [], ip: [] };
		for (let s in r.items) {
			let i = parse_item(s, lists);
			if (!i)
				continue;
			if (i.kind in [ 'domain', 'ip' ])
				push(x[i.kind], i.value);
			else if (i.kind == 'list')
				for (let ip in [ false, true ]) {
					let f = file(i.value, ip), code = i.code ?? 'ALL';
					if (has(f, code))
						push(x[ip ? 'ip' : 'domain'], `ext:${f}:${code}`);
				}
			else
				push(x[i.kind == 'geoip' ? 'ip' : 'domain'], `${i.kind}:${i.value}`);
		}
		if (length(x.domain) || length(x.ip))
			push(out, x);
	}
	return out;
};

// Наши списки. Подчёркивание в начале: имя своего списка таким быть не может.
//   _sub-…: файлы, на которые ссылается подписка. _full-…: полные стандартные, в пакете не все разделы
export const STOCK = [ '_sub-geosite', '_sub-geoip', '_full-geosite', '_full-geoip' ];

// geosite: и geoip: ищем в файле подписки, в пакете, в полном файле. Пока раздел не скачан, условие пропускается.
// links: { geosite: ссылка, geoip: ссылка } из подписки. -> { список: [ разделы ] }: что нужно скачать
export function localize(c, has, links) {
	let need = {};
	for (let k in STOCK)
		need[k] = [];
	let one = (s) => {
		// Имя файла без папок: по нему служба читает и пишет от root
		let ext = type(s) == 'string' ? match(s, /^!?ext(-[a-z]+)?:!?(.*)$/is) : null;
		if (ext && !full(split(ext[2], ':')[0], /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/s))
			return null;
		let m = type(s) == 'string' ? match(s, /^(!?)(geosite|geoip):(!?)([^@]+)(@.*)?$/s) : null;
		if (!m)
			return s;
		let code = uc(m[4]), whole = code + uc(m[5] ?? ''), kind = m[2], ip = kind == 'geoip';
		let from = (name) => has(file(name, ip), code) ? `${m[1]}ext:${file(name, ip)}:${m[3]}${m[4]}${m[5] ?? ''}` : null;
		let theirs = from('_sub-' + kind), ours = has(kind + '.dat', whole) || has(kind + '.dat', code);
		if (links?.[kind])
			push(need['_sub-' + kind], code);
		if (theirs || ours)
			return theirs ?? s;
		push(need['_full-' + kind], code);
		return from('_full-' + kind);
	};
	// Пустое условие подошло бы ко всему, поэтому запись без него убираем целиком
	let clean = (o, fields) => {
		if (type(o) != 'object')
			return o;
		o = { ...o };
		let empty = false;
		for (let k in fields) {
			if (o[k] == null)
				continue;
			let was = type(o[k]) == 'array' ? o[k] : [ o[k] ], now = filter(map(was, one), (s) => s != null);
			empty = empty || length(was) && !length(now);
			o[k] = now;
		}
		return empty ? null : o;
	};
	c.routing.rules = filter(map(c.routing.rules, (r) => clean(r, [ 'domain', 'domains', 'ip', 'source', 'sourceIP', 'localIP' ])), (r) => r != null);
	c.dns.servers = filter(map(c.dns.servers, (s) => clean(s, [ 'domains', 'expectIPs', 'expectedIPs', 'unexpectedIPs' ])), (s) => s != null);
	let hosts = {};
	for (let k, v in c.dns.hosts ?? {}) {
		k = one(k);
		if (k != null)
			hosts[k] = v;
	}
	c.dns.hosts = hosts;
	for (let k in STOCK)
		need[k] = sort(uniq(need[k]));
	return need;
};
