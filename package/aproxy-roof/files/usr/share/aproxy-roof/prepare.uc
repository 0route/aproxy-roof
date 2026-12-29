// Собирает из подписки конфиг и проверяет его. Отдельный процесс, чтобы не держать службу.
// Вход:  RUN/prepare.json { sub, server (имя или null), exclude, resolvers, ipv6, no6, own: [имена мимо туннеля], engine, rules, rest, lists, geo, fail }
// Выход: RUN/next.json, RUN/next.meta { own: [адрес . порт], probe, routes, need }. Код 0: годен, 2: не разобран, 3: ядро не приняло.
'use strict';

import * as fs from 'fs';
import { RUN, ETC, SHARE, GEO, read, write, parse, parse_sub, limited, matcher } from 'aproxy-roof.util';
import { lookup } from 'aproxy-roof.resolve';
import { names, build, endpoints, probe_url, pick, narrow } from 'aproxy-roof.xconf';
import { compile, localize, without_vpn } from 'aproxy-roof.rules';
import { load } from 'aproxy-roof.geo';
import { summary } from 'aproxy-roof.route';
import { save, binary } from 'aproxy-roof.engine';

let o = parse(read(RUN + '/prepare.json') ?? '');
let doc = parse_sub(read(o?.sub)), hit = length(o?.exclude) && o.server == null ? matcher(o.exclude) : null;
doc = hit ? narrow(doc, hit) : pick(doc, o?.server);
if (!doc)
	exit(2);

let known = parse(read(ETC + '/hosts.json') ?? '') ?? {}, hosts = {};
let wanted = uniq([ ...o.own, ...names(doc) ]), found = lookup(wanted, o.resolvers, o.ipv6);
for (let n in wanted)
	if (found[n] ?? known[n])
		hosts[n] = found[n] ?? known[n];
write(ETC + '/hosts.json', sprintf('%J', hosts));

let codes = {};
let has = (file, code) => (codes[file] ??= load(GEO + '/' + file, []))[code];
let own = compile(o.fail ? without_vpn(o.rules ?? [], o.fail) : o.rules ?? [], o.lists ?? [], has);
let probe = probe_url(doc);
let c = build(doc, { hosts, resolvers: o.resolvers, ipv6: o.ipv6, no6: o.no6, domains: o.own, own, rest: o.rest, log: o.log, fail: o.fail });
let need = localize(c, has, o.geo), routes = summary(c);
fs.unlink(RUN + '/next.json');
if (!save(o.engine, c, RUN + '/next.json', { hosts, resolvers: o.resolvers, ipv6: o.ipv6, probe }))
	exit(3);
write(RUN + '/next.meta', sprintf('%J', { own: endpoints(doc, hosts), probe, routes, need }));

exit(limited(150, [ SHARE + '/core-test.sh', binary(o.engine), GEO, RUN + '/next.json' ]) == 0 ? 0 : 3);
