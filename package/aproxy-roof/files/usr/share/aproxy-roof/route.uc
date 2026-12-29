// Ответ «через что пойдёт сайт». Отдельный процесс, чтобы не задерживать службу.
// ARGV: файл { host, ipv6, routes }, в него же пишется ответ
'use strict';

import { GEO, read, write, parse } from 'aproxy-roof.util';
import { lookup } from 'aproxy-roof.resolve';
import { load } from 'aproxy-roof.geo';
import { explain, sections } from 'aproxy-roof.route';

let o = parse(read(ARGV[0]) ?? '');
if (!o)
	exit(1);
let ips = iptoarr(o.host) ? [] : lookup([ o.host ], [ '127.0.0.1' ], o.ipv6)[o.host] ?? [];
// Файл читаем один раз, сразу все нужные разделы
let need = sections(o.routes), files = {};
write(ARGV[0], sprintf('%J', explain(o.routes, o.host, ips, (file, code) => {
	let d = (files[file] ??= load(GEO + '/' + file, need[file] ?? [ code ]))[code];
	return type(d) == 'string' ? d : null;
})));
