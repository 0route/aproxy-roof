// Есть ли интернет у провайдера, мимо туннеля и dnsmasq. Код 0: есть.
// Сверяем адрес в ответе, чтобы не принять страницу оплаты за интернет.
'use strict';

import * as fs from 'fs';
import * as uloop from 'uloop';
import { request } from 'aproxy-roof.http';

uloop.init();
// Публичные DNS на случай, если у провайдера DNS не работает или не задан
let resolvers = uniq([ ...filter(split(ARGV[0] ?? '', ','), (r) => iptoarr(r)), '77.88.8.8', '1.1.1.1' ]);
let targets = [ ARGV[1], 'http://www.gstatic.com/generate_204', 'http://cp.cloudflare.com/generate_204', 'http://mirror.yandex.ru/debian/README' ];
let left = 0;

// Все запросы сразу: без интернета каждый ждёт несколько секунд
let hosts = {}, ask = '';
for (let t in uniq(targets)) {
	let m = match(t ?? '', /^http:\/\/([A-Za-z0-9][A-Za-z0-9.-]*)\//s);
	if (!m)
		continue;
	hosts[m[1]] = { url: t };
	for (let r in resolvers)
		ask += `(nslookup -type=a ${m[1]} ${r} 2>/dev/null | sed 's/^/${m[1]} /') & `;
}
if (!length(ask))
	exit(1);
let p = fs.popen(ask + 'wait', 'r');
// Первые «Address:» это сам DNS-сервер
for (let l in split(p.read('all') ?? '', '\n')) {
	let m = match(l, /^(\S+) Address[^:]*: *([0-9.]+)$/);
	if (m && hosts[m[1]] && !(m[2] in resolvers))
		hosts[m[1]].ip = m[2];
}
p.close();
for (let h, t in hosts) {
	if (!t.ip)
		continue;
	left++;
	request({ url: t.url, proxy: 'http://' + t.ip, timeout: 6, max: 65536 }, (err, r) => {
		if (!err && (r.status == 204 || r.status == 200 && match(r.body, /debian\.org/)))
			exit(0);
		if (!--left)
			exit(1);
	});
}
if (!left)
	exit(1);
uloop.run();
exit(1);
