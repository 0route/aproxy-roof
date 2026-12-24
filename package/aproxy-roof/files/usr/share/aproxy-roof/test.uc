// Отклик и скорость серверов, через отдельный процесс ядра.
// Вход:  RUN/test.json { kind: 'ping' | 'speed', names: [имя, '@direct', '@vpn'], sub, resolvers, ipv6, engine, direct_url, speed_url }
// Выход: RUN/results.json { имя: { delay (мс, 0: нет ответа), speed (бит/с, 0: не скачалось) } }
'use strict';

import * as fs from 'fs';
import * as uloop from 'uloop';
import * as ubus from 'ubus';
import { request } from 'aproxy-roof.http';
import { lookup } from 'aproxy-roof.resolve';
import { RUN, read, write, parse, parse_sub } from 'aproxy-roof.util';
import { instance, save as save_config } from 'aproxy-roof.engine';
import { PORT_PROBE, PORT_TEST, test_config, test_names } from 'aproxy-roof.xconf';

const FILE = RUN + '/test-xray.json', SERVICE = 'aproxy-roof-test';
const PING = 'http://www.gstatic.com/generate_204';
const LIMIT = 25000000, SECONDS = 10;

let o = parse(read(RUN + '/test.json') ?? '');
let results = parse(read(RUN + '/results.json') ?? '') ?? {};
let bus = ubus.connect();
let mine = filter(o.names, (n) => substr(n, 0, 1) != '@');

function done(code) {
	bus.call('service', 'delete', { name: SERVICE });
	fs.unlink(FILE);
	exit(code);
}

function save(name, values) {
	results[name] = { ...(results[name] ?? {}), ...values };
	write(RUN + '/results.json', sprintf('%J', results));
}

uloop.init();
uloop.signal('SIGTERM', () => done(1));

if (length(mine)) {
	let doc = parse_sub(read(o.sub)), hosts = lookup(test_names(doc, mine), o.resolvers, o.ipv6);
	let c = test_config(doc, mine, hosts, o.ipv6);
	if (!save_config(o.engine, c, FILE, { hosts, resolvers: o.resolvers, ipv6: o.ipv6, probe: PING, strict: true }))
		done(2);
	let core = instance(o.engine, FILE, 60), mount = core.mount;
	delete core.mount;
	bus.call('service', 'set', { name: SERVICE, instances: { xray: { ...core,
		jail: { name: SERVICE, ronly: true, requirejail: true, mount },
		stdout: false, stderr: false
	} } });
	let port = sprintf(':%04X 00000000:0000 0A', PORT_TEST), ready = false;
	for (let i = 0; i < 40 && !ready; i++) {
		ready = index(fs.readfile('/proc/net/tcp') ?? '', port) >= 0;
		if (!ready)
			sleep(200);
	}
	if (!ready)
		done(2);
	// При нехватке памяти ядро закроет проверку раньше VPN
	let pid = bus.call('service', 'list', { name: SERVICE })?.[SERVICE]?.instances?.xray?.pid;
	if (pid)
		system(`for p in ${pid} $(pgrep -P ${pid}); do echo 900 > /proc/$p/oom_score_adj; done 2>/dev/null`);
}

let proxy = (name) => name == '@direct' ? null : 'http://127.0.0.1:' + (name == '@vpn' ? PORT_PROBE : PORT_TEST + index(mine, name));

// Два запроса, берём лучший: первый включает рукопожатие
function ping(name, next) {
	let best = 0, left = 2, again;
	again = () => request({ url: PING, proxy: proxy(name), timeout: 5 }, (err, r) => {
		if (!err && r.status == 204 && (!best || r.ms < best))
			best = max(1, r.ms);
		if (err || !--left) {
			save(name, { delay: best });
			return next();
		}
		again();
	});
	again();
}

function speed(name, next) {
	request({ url: name == '@direct' ? o.direct_url : o.speed_url, proxy: proxy(name), timeout: SECONDS + 5, enough: LIMIT, seconds: SECONDS }, (err, r) => {
		save(name, { speed: !err && r.status == 200 && r.data_ms > 0 ? int(r.got * 8000 / r.data_ms) : 0 });
		next();
	});
}

// Отклик по четыре сервера сразу, скорость по одному
let queue = [ ...o.names ], active = 0, step;
step = () => {
	while (length(queue) && active < (o.kind == 'ping' ? 4 : 1)) {
		active++;
		(o.kind == 'ping' ? ping : speed)(shift(queue), () => { active--; step(); });
	}
	if (!active)
		done(0);
};
uloop.timer(180000, () => done(3));
step();
uloop.run();
done(0);
