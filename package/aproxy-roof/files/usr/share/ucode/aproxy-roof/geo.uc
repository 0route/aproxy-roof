// Файлы geosite.dat и geoip.dat и списки в тексте. Из файла берутся только нужные разделы:
// целиком он может занимать 100 МБ.
//   geosite: entry { 1: код, 2: domain { 1: вид, 2: значение } }
//   geoip:   entry { 1: код, 2: cidr { 1: адрес, 2: длина } }
'use strict';

import * as fs from 'fs';
import { full } from 'aproxy-roof.util';

const MAX_ENTRY = 33554432; const CODE = /^[A-Z0-9_!@.-]{1,100}$/s;

function varint(s, at) {
	let v = 0, k = 1;
	for (let i = 0; i < 5; i++) {
		let b = ord(s, at + i);
		if (b == null)
			return null;
		v += (b & 127) * k;
		if (b < 128)
			return [ v, at + i + 1 ];
		k *= 128;
	}
	return null;
}

export function number(v) {
	let out = '';
	for (; v > 127; v = int(v / 128))
		out += chr(v % 128 + 128);
	return out + chr(v);
};

let field = (n, s) => chr(n * 8 + 2) + number(length(s)) + s;

// Начало файла похоже на dat: длина раздела, потом его код
export function is_dat(head) {
	let len = ord(head, 0) == 10 ? varint(head, 1) : null;
	return !!len && len[0] > 2 && ord(head, len[1]) == 10 && full(substr(head, len[1] + 2, ord(head, len[1] + 1)), /^[A-Za-z0-9_!@.-]{1,100}$/s);
};

// Перебор разделов из потока. read(n): следующая часть или пусто.
// want(код, длина): нужен ли раздел, entry(код, данные). -> false: это не dat
export function walk(read, want, entry) {
	// at: место в буфере. Сам буфер режем только при чтении, копировать его на каждом разделе долго
	let buf = read(65536) ?? '', at = 0, any = false;
	let more = () => { let d = read(65536); if (!length(d)) return false; buf = substr(buf, at) + d; at = 0; return true; };
	while (true) {
		while (length(buf) - at < 256 && more());
		if (at >= length(buf))
			return any;
		let len = ord(buf, at) == 10 ? varint(buf, at + 1) : null;
		if (!len || len[0] < 2 || len[0] > MAX_ENTRY || ord(buf, len[1]) != 10)
			return false;
		let code = uc(substr(buf, len[1] + 2, ord(buf, len[1] + 1)));
		if (!full(code, CODE))
			return false;
		any = true;
		at = len[1];
		let left = len[0], keep = want(code, left), parts = [];
		while (length(buf) - at < left) {
			left -= length(buf) - at;
			if (keep)
				push(parts, substr(buf, at));
			at = 0;
			buf = read(65536) ?? '';
			if (!length(buf))
				return false;   // оборвался
		}
		if (keep)
			entry(code, join('', [ ...parts, substr(buf, at, left) ]));
		at += left;
	}
};

export function pack(data) {
	return field(1, data);
};

// geoip: первое поле вложенной записи это адрес, строка
export function is_ip_entry(data) {
	let at = 2 + ord(data, 1), len = ord(data, at) == 18 ? varint(data, at + 1) : null;
	return !!len && ord(data, len[1]) == 10;
};

// Записи раздела: cb(вид или длина сети, значение). Вернёт false: дальше не нужно
export function each(data, cb) {
	let at = 2 + ord(data, 1), ip = is_ip_entry(data);
	while (at < length(data)) {
		let key = ord(data, at), len = varint(data, at + 1);
		if (!len)
			break;
		if (key != 18) {
			at = (key & 7) == 2 ? len[1] + len[0] : len[1];
			continue;
		}
		let end = len[1] + len[0], p = len[1], kind = 0, value = '', bits = 0;
		while (p < end) {
			let k = ord(data, p), v = varint(data, p + 1);
			if (!v)
				break;
			if ((k & 7) == 2) {
				if (k == (ip ? 10 : 18))
					value = substr(data, v[1], v[0]);
				p = v[1] + v[0];
			} else {
				if (ip && k == 16)
					bits = v[0];
				else if (!ip && k == 8)
					kind = v[0];
				p = v[1];
			}
		}
		if (cb(ip ? bits : kind, value) === false)
			return;
		at = end;
	}
};

// Раздел -> { domain, domain_suffix, domain_keyword, domain_regex, ip_cidr }
export function decode(data) {
	let out = {}, ip = is_ip_entry(data);
	const KIND = [ 'domain_keyword', 'domain_regex', 'domain_suffix', 'domain' ];
	each(data, (n, value) => {
		if (ip)
			push(out.ip_cidr ??= [], arrtoip(map(split(value, ''), (c) => ord(c))) + '/' + n);
		else if (KIND[n])
			push(out[KIND[n]] ??= [], value);
	});
	return out;
};

// Разделы файла. codes пуст: только список кодов. Читаем заголовки, ненужные разделы перескакиваем
export function load(path, codes) {
	let f = fs.open(path, 'r'), out = {}, at = 0;
	while (f) {
		f.seek(at);
		let head = f.read(128), len = length(head) && ord(head, 0) == 10 ? varint(head, 1) : null;
		if (!len || len[0] < 2 || len[0] > MAX_ENTRY || ord(head, len[1]) != 10)
			break;
		let code = uc(substr(head, len[1] + 2, ord(head, len[1] + 1)));
		if (!full(code, CODE))
			break;
		out[code] = true;
		at += len[1];
		if (code in codes) {
			f.seek(at);
			out[code] = f.read(len[0]);
		}
		at += len[0];
	}
	f?.close();
	return out;
};

// Есть ли сайт в разделе. names: он сам и домены выше, other(вид, значение): проверка слов и выражений.
// Сайты ищем сразу по байтам записи: в списках рекламы сотни тысяч строк, перебор занимает секунды.
// plain: список из текста, слов и выражений в нём нет
export function has_domain(data, host, names, other, plain) {
	let hit = false, found = (kind, v) => length(v) < 128 && index(data, chr(8) + chr(kind) + field(2, v)) >= 0;
	for (let n in names)
		if (found(2, n))
			return true;
	if (found(3, host))
		return true;
	// Остальное разбираем полностью, записи с сайтами перескакиваем
	for (let at = 2 + ord(data, 1), end = plain ? 0 : length(data); at < end && !hit; ) {
		let len = ord(data, at + 1), kind = ord(data, at + 3);
		if (ord(data, at) == 18 && len < 128 && ord(data, at + 2) == 8 && (kind == 2 || kind == 3)) {
			at += 2 + len;
			continue;
		}
		let l = varint(data, at + 1);
		if (!l)
			break;
		let next = (ord(data, at) & 7) == 2 ? l[1] + l[0] : l[1];
		if (ord(data, at) == 18)
			each(chr(10) + chr(0) + substr(data, at, next - at), (k, v) => !(hit = !(k in [ 2, 3 ]) && other(k, v)));
		at = next;
	}
	return hit;
};

// Адрес без лишних битов: 1.2.3.4/24 -> 1.2.3.0
function network(ip, bits) {
	return map(ip, (b, i) => bits >= i * 8 + 8 ? b : bits <= i * 8 ? 0 : b & (255 << (i * 8 + 8 - bits)) & 255);
}

let ip_field = (ip, bits) => field(1, join('', map(ip, (b) => chr(b)))) + (bits ? chr(16) + number(bits) : '');

// Есть ли адрес в разделе: ищем каждую сеть, в которую он может входить
export function has_ip(data, ip) {
	for (let bits = length(ip) * 8; bits >= 0; bits--)
		if (index(data, field(2, ip_field(network(ip, bits), bits))) >= 0)
			return true;
	return false;
};

// Адрес или сеть -> [ байты, длина ]
export function cidr(s) {
	let m = match(s, /^([0-9a-fA-F.:]+)(\/([0-9]{1,3}))?$/), a = m ? iptoarr(m[1]) : null;
	if (!a)
		return null;
	let max = length(a) * 8, bits = m[3] != null ? int(m[3], 10) : max;
	return bits <= max ? [ a, bits ] : null;
};

// Строка списка: «youtube.com», «0.0.0.0 ads.example», «||ads.example^», «1.2.3.0/24»
// -> [ 'domain' | 'ip', запись ]
const DOMAIN = /^[a-z0-9_-]+(\.[a-z0-9_-]+)+$/s;
let domain = (s) => field(2, chr(8) + chr(2) + field(2, s));

export function text_line(s) {
	// Почти все строки: просто домен. Полный разбор каждой в разы дольше. С цифрой в конце может быть адрес
	let name = substr(s, 0, 8) == '0.0.0.0 ' ? substr(s, 8) : substr(s, 0, 10) == '127.0.0.1 ' ? substr(s, 10) : s, last = ord(name, -1);
	if (last >= 97 && last <= 122 && match(name, DOMAIN))
		return [ 'domain', domain(name) ];
	s = lc(trim(replace(s, /[#;!].*$/, '')));
	if (!length(s))
		return null;
	let m = match(s, /^(0\.0\.0\.0|127\.0\.0\.1|::1?)[[:space:]]+([^[:space:]]+)$/);
	s = replace(replace(m ? m[2] : s, /^(\|\||\*\.|\.|domain:)/, ''), /\^.*$/, '');
	let net = cidr(s);
	if (net)
		return [ 'ip', field(2, ip_field(network(...net), net[1])) ];
	return full(s, DOMAIN) ? [ 'domain', domain(s) ] : null;
};

// Один раздел из готовых записей
export function section(code, records) {
	return field(1, field(1, code) + join('', records));
};
