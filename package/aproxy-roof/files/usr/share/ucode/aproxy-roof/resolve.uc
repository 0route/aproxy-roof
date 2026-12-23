// Адреса серверов через DNS провайдера, мимо перехвата.
'use strict';

import * as fs from 'fs';
import { is_host } from 'aproxy-roof.util';

const TOGETHER = 8, MAX_NAMES = 64, MAX_ADDRS = 4;

// -> { имя: [адреса] }. Запросы параллельно, ожидание ответа 5 секунд.
export function lookup(names, resolvers, ipv6) {
	let out = {};
	names = slice(filter(uniq(names), is_host), 0, MAX_NAMES);
	resolvers = slice(filter(resolvers ?? [], (r) => iptoarr(r)), 0, 3);
	for (let at = 0; at < length(names) && length(resolvers); at += TOGETHER) {
		let ask = '', got = {};
		for (let n in slice(names, at, at + TOGETHER))
			for (let i, r in resolvers)
				for (let t in ipv6 ? [ 'a', 'aaaa' ] : [ 'a' ])
					ask += `(nslookup -type=${t} ${n} ${r} 2>/dev/null | sed 's/^/${n} ${i}${t} /') & `;
		let p = fs.popen(ask + 'wait', 'r');
		if (!p)
			break;
		let answer = {};
		for (let l in split(p.read('all') ?? '', '\n')) {
			let m = match(l, /^(\S+) ([0-9])(\S+) (Name|Address[^:]*):[[:space:]]*(\S+)$/);
			if (!m)
				continue;
			// до «Name:» идёт адрес самого DNS-сервера
			let k = `${m[1]} ${m[2]}${m[3]}`;
			if (m[4] == 'Name')
				answer[k] = true;
			else if (answer[k] && iptoarr(m[5])) {
				got[m[1]] ??= {};
				push(got[m[1]][m[2]] ??= [], m[5]);
			}
		}
		p.close();
		for (let n, by in got)
			for (let i in [ 0, 1, 2 ])
				if (by['' + i] && !out[n])
					out[n] = slice(sort(uniq(by['' + i])), 0, MAX_ADDRS);
		// DNS не ответил ни разу, дальше не спрашиваем
		if (!length(got))
			break;
	}
	return out;
};
