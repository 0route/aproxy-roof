// Собирает из подписки конфиг и проверяет его. Отдельный процесс, чтобы не держать службу.
// Вход:  RUN/prepare.json { sub, server (имя или null), resolvers, ipv6, no6, own: [имена мимо туннеля] }
// Выход: RUN/next.json, RUN/next.meta { own: [адрес . порт], probe }. Код 0: годен, 2: не разобран, 3: Xray не принял.
'use strict';

import * as fs from 'fs';
import { RUN, ETC, SHARE, XRAY, GEO, read, write, parse, parse_sub } from 'aproxy-roof.util';
import { lookup } from 'aproxy-roof.resolve';
import { names, build, endpoints, probe_url, pick } from 'aproxy-roof.xconf';

let o = parse(read(RUN + '/prepare.json') ?? '');
let doc = pick(parse_sub(read(o?.sub)), o?.server);
if (!doc)
	exit(2);

let known = parse(read(ETC + '/hosts.json') ?? '') ?? {}, hosts = {};
let wanted = uniq([ ...o.own, ...names(doc) ]), found = lookup(wanted, o.resolvers, o.ipv6);
for (let n in wanted)
	if (found[n] ?? known[n])
		hosts[n] = found[n] ?? known[n];
write(ETC + '/hosts.json', sprintf('%J', hosts));

let c = build(doc, { hosts, resolvers: o.resolvers, ipv6: o.ipv6, no6: o.no6, domains: o.own });
fs.unlink(RUN + '/next.json');
if (!write(RUN + '/next.json', sprintf('%J', c)))
	exit(3);
fs.chown(RUN + '/next.json', 'root', 'aproxy-roof');
fs.chmod(RUN + '/next.json', 0640);
write(RUN + '/next.meta', sprintf('%J', { own: endpoints(doc, hosts), probe: probe_url(doc) }));

exit(system([ SHARE + '/xray-test.sh', XRAY, GEO, RUN + '/next.json' ], 150000) == 0 ? 0 : 3);
