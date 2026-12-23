// Служба Aproxy Roof. При любой ошибке перехват снимается, трафик идёт напрямую.
'use strict';

import * as fs from 'fs';
import * as uloop from 'uloop';
import * as ubus from 'ubus';
import * as uci from 'uci';
import { request, later } from 'aproxy-roof.http';
import * as net from 'aproxy-roof.net';
import * as subs from 'aproxy-roof.sub';
import { PORT_PROBE, servers, find } from 'aproxy-roof.xconf';
import { ETC, RUN, SHARE, XRAY, GEO, log, read, write, line, parse, parse_sub, full, run, output,
	parse_time, jitter } from 'aproxy-roof.util';

const STATE = ETC + '/state.json', SUB = ETC + '/sub.json', BAD_SUB = RUN + '/sub.bad', NEW_SUB = RUN + '/sub.new', NEXT_SUB = RUN + '/sub.next', RESULTS = RUN + '/results.json';
const TICK = 5000;
const BACKOFF = [ 2, 5, 15, 60, 300 ];
const BAD_FOR = 1800;                  // с, не пробовать повторно подписку, которая не дала связи
const HEAL = 600;                      // с, как часто обновлять адреса и подписку, если серверы недоступны
const UPDATE = '/var/run/aproxy-roof-update';   // не /tmp: папка только для root

uloop.init();
let bus = ubus.connect();
let cfg = uci.cursor();
fs.mkdir(ETC, 0700);
fs.mkdir(RUN, 0750);
fs.chmod(RUN, 0750);
fs.chown(RUN, 'root', 'aproxy-roof');

let st = parse(read(STATE) ?? '') ?? {};   // url, server (null = автовыбор), sub, update
let opt = {}, dev = {};
let vpn = {
	want: false,
	running: false,
	up: false,         // перехват включён
	devices: null,     // перехваченные интерфейсы
	gen: 0,            // растёт при отвязке, старые ответы отбрасываются
	heal_at: 0,
	pid: null,
	started: 0, fails: 0, crashes: 0, retry_at: 0, probing: false, next_probe: 0,
	preparing: false, meta: null, trial: false,
	delay: null,       // мс
	wan: null,         // DNS и IPv6 провайдера на момент подготовки конфига
	ok_since: 0,       // с этого времени есть интернет, от него считается пробный срок
	checked: false,    // большая проверка пройдена
	frozen: false,     // соединения замирают
	big_at: 0, big_fails: 0, big_busy: false
};
let error = null, gone = 0, updating = null, config_timer, xray = {};

// в ucode функция должна быть объявлена до использования
let trial_failed, refresh, kick;

function save() {
	if (!write(STATE, sprintf('%J', st)))
		log('state: не записан, нет места?');
}

function load_options() {
	cfg.unload('aproxy-roof');
	cfg.load('aproxy-roof');
	let g = (k, d) => cfg.get('aproxy-roof', 'main', k) ?? d;
	let nets = g('network', [ 'lan' ]);
	opt = {
		enabled: g('enabled', '1') == '1',
		// Файл больше 150 КБ по http://, доступный напрямую и через VPN
		big: g('check_url', 'http://mirror.yandex.ru/debian/dists/stable/main/Contents-all.gz'),
		// Файл для замера скорости через VPN
		speed: g('speed_url', 'http://speed.cloudflare.com/__down?bytes=25000000'),
		agent: g('sub_agent', 'AproxyRoof/' + line(SHARE + '/version')),
		networks: type(nets) == 'array' ? nets : split(nets, /\s+/)
	};
}

function load_device() {
	let b = bus.call('system', 'board') ?? {};
	// Постоянный номер устройства, создаётся один раз
	if (!full(line(ETC + '/hwid'), /^[a-zA-Z0-9-]{16,64}$/s))
		write(ETC + '/hwid', 'owrt-' + replace(line('/proc/sys/kernel/random/uuid'), /-/g, '') + '\n');
	let model = trim(replace(b.model ?? 'OpenWrt', /[^0-9A-Za-z ._,\/()+&-]/g, ' '));
	dev = {
		hwid: line(ETC + '/hwid'), model: substr(length(model) ? model : 'OpenWrt', 0, 64),
		openwrt: b.release?.version ?? 'unknown'
	};
}

let linked = () => !!st.url;
let sub_ok = () => st.sub?.status == 'active';

function interfaces() {
	return bus.call('network.interface', 'dump')?.interface ?? [];
}

function lan_devices() {
	let out = [];
	for (let i in interfaces())
		if (i.interface in opt.networks && i.up && (i.l3_device ?? i.device))
			push(out, i.l3_device ?? i.device);
	return uniq(out);
}

function uplink() {
	let dns = [], ipv6 = false, route = false;
	for (let i in interfaces()) {
		if (!i.up || i.interface in opt.networks)
			continue;
		push(dns, ...(i['dns-server'] ?? []));
		for (let r in i.route ?? [])
			if (r.mask == 0 && r.target in [ '::', '0.0.0.0' ]) {
				route = true;
				if (r.target == '::')
					ipv6 = true;
			}
	}
	// nslookup не принимает link-local без интерфейса
	return { dns: uniq(filter(dns, (a) => iptoarr(a) && !match(a, /^fe80/i))), ipv6, route };
}

// При изменении конфиг готовится заново
let wan_key = (up) => sprintf('%J', [ up.dns, up.ipv6, net.has6() ]);

function intercept(on, why) {
	if (on == vpn.up)
		return;
	if (on) {
		let d = lan_devices();
		vpn.devices = sprintf('%J', d);
		if (!length(d) || !net.guard(uplink().dns) || !net.up(d, vpn.meta?.own ?? [])) {
			net.down();
			error = 'net';
			return;
		}
	} else
		net.down();
	vpn.up = on;
	net.flush_dns();
	log('трафик дома: %s%s', on ? 'через VPN' : 'напрямую', why ? ' (' + why + ')' : '');
}

function xray_stop() {
	vpn.running = false;
	vpn.pid = null;
	bus.call('service', 'delete', { name: 'aproxy-roof-xray' });
}

function mem_limit() {
	let m = match(read('/proc/meminfo') ?? '', /MemTotal: +(\d+)/);
	let mb = m ? int(+m[1] / 1024) : 256;
	return max(80, min(int(mb * 0.4), 512));
}

// Прервать пробу и повторить её позже
function postpone() {
	if (!vpn.trial)
		return;
	vpn.trial = false;
	if (!fs.access(NEXT_SUB))
		fs.rename(NEW_SUB, NEXT_SUB);
}

function xray_start() {
	if (!net.guard(uplink().dns)) {
		postpone();
		error = 'net';
		vpn.retry_at = time() + 60;
		return;
	}
	vpn.started = time();
	vpn.next_probe = 0;
	vpn.fails = 0;
	vpn.ok_since = time();
	vpn.checked = vpn.frozen = false;
	vpn.delay = null;
	vpn.big_fails = 0;
	vpn.big_at = time() + 10;
	fs.chown(RUN + '/xray.json', 'root', 'aproxy-roof');
	fs.chmod(RUN + '/xray.json', 0640);
	bus.call('service', 'set', {
		name: 'aproxy-roof-xray',
		instances: { xray: {
			command: [ XRAY, 'run', '-c', RUN + '/xray.json' ],
			env: { XRAY_LOCATION_ASSET: GEO, GOMEMLIMIT: mem_limit() + 'MiB', GOGC: '50' },
			user: 'aproxy-roof', group: 'aproxy-roof', no_new_privs: true, capabilities: '/etc/capabilities/aproxy-roof.json',
			// capabilities в procd работают только вместе с jail
			// NET_ADMIN для tproxy, NET_BIND_SERVICE для UDP-ответов с портов 53 и 443
			jail: { name: 'aproxy-roof-xray', ronly: true, requirejail: true,
				mount: { [RUN + '/xray.json']: '0', [GEO]: '0', '/etc/ssl/certs': '0' } },
			limits: { nofile: '16384 16384' }, stdout: false, stderr: true
		} }
	});
	vpn.running = true;
}

function xray_pid() {
	return bus.call('service', 'list', { name: 'aproxy-roof-xray' })?.['aproxy-roof-xray']?.instances?.xray?.pid;
}

function xray_died() {
	if (!vpn.running)
		return;
	intercept(false, 'Xray остановился');
	xray_stop();
	if (time() - vpn.started > 600)
		vpn.crashes = 0;
	let wait = BACKOFF[min(vpn.crashes++, length(BACKOFF) - 1)];
	vpn.retry_at = time() + wait;
	error = 'xray';
	if (vpn.trial)
		trial_failed();
	else
		log('Xray остановился, запуск через %d с', wait);
}

// Сохранить подписку как рабочую и обновить имя выбранного сервера
function accept(path) {
	write(SUB, read(path));
	fs.unlink(path);
	fs.unlink(BAD_SUB);
	vpn.rename?.();
	vpn.rename = null;
}

// Новая подписка: проверка, пробный запуск, сохранение
let prepare;
prepare = function(path, trial) {
	if (vpn.preparing)
		return;
	vpn.preparing = true;
	let gen = vpn.gen, up = uplink();
	vpn.wan = wan_key(up);
	// Имя могло измениться из-за счётчика трафика. Сервера больше нет: автовыбор
	let name = st.server, server = name, rename;
	if (name) {
		let list = map(servers(parse_sub(read(path))), (s) => s.name);
		let i = find(list, name);
		server = i < 0 ? null : list[i];   // list[-1] в ucode это последний элемент
		if (server != name)
			rename = () => {
				if (st.server !== name)
					return;
				if (!server)
					log('выбранного сервера нет в подписке, включён автовыбор');
				st.server = server;
				save();
			};
	}
	// На пробе выбор не меняем, подписка может откатиться
	if (trial)
		vpn.rename = rename;
	else
		rename?.();
	let own = filter([ 'aproxy.net', subs.host(st.url) ], (x) => x);
	write(RUN + '/prepare.json', sprintf('%J', { sub: path, server, resolvers: up.dns, ipv6: up.ipv6, no6: !net.has6(), own: uniq(own) }));
	uloop.process('/usr/bin/ucode', [ SHARE + '/prepare.uc' ], {}, (rc) => {
		vpn.preparing = false;
		// За это время роутер отвязали или сменили ссылку
		if (vpn.gen != gen)
			return kick();
		if (rc != 0) {
			log('конфиг не подошёл (%d)', rc);
			if (trial) {
				write(BAD_SUB, read(path));
				if (!vpn.running || !vpn.up)
					error = 'config';
				if (fs.access(SUB))
					fs.unlink(path);
				else
					vpn.retry_at = time() + 300;
			} else if (st.server && st.server === name) {
				st.server = null;
				save();
				vpn.retry_at = 0;
				vpn.reselect = vpn.running;
			} else {
				error = 'config';
				vpn.retry_at = time() + 300;
			}
			return;
		}
		let same = read(RUN + '/next.json') === read(RUN + '/xray.json');
		vpn.meta = parse(read(RUN + '/next.meta'));
		if (same && vpn.running) {
			fs.unlink(RUN + '/next.json');
			if (trial)
				accept(path);
			return;
		}
		if (!vpn.want)
			return trial ? accept(path) : null;
		if (vpn.up)
			intercept(false, 'смена конфига');
		xray_stop();
		fs.rename(RUN + '/next.json', RUN + '/xray.json');
		vpn.trial = trial && fs.access(SUB) && read(SUB) !== read(path);
		if (trial && !vpn.trial)
			accept(path);
		xray_start();
	});
};

trial_failed = function() {
	vpn.trial = false;
	vpn.rename = null;
	write(BAD_SUB, read(NEW_SUB) ?? '');
	fs.unlink(NEW_SUB);
	error = 'config';
	log('новый конфиг не дал связи, возвращаю прежний');
	intercept(false, 'возврат конфига');
	xray_stop();
	fs.unlink(RUN + '/xray.json');
	vpn.retry_at = 0;
};

// Есть ли интернет у провайдера. Если нет, конфиг и Xray не трогаем.
let direct_busy = false;
function direct(cb) {
	let up = uplink();
	if (!up.route)
		return cb(false);
	if (direct_busy)
		return;
	direct_busy = true;
	uloop.process('/usr/bin/ucode', [ SHARE + '/direct.uc', join(',', up.dns), vpn.meta?.probe ?? '' ], {}, (rc) => {
		direct_busy = false;
		cb(rc == 0);
	});
}

function no_internet() {
	if (error != 'no_internet')
		log('у провайдера нет интернета, ждём');
	error = 'no_internet';
	vpn.fails = 0;
	vpn.ok_since = 0;
	vpn.next_probe = time() + 5;
	// Снимаем перехват, чтобы открывалась страница провайдера
	intercept(false, 'у провайдера нет интернета');
}

function internet_back() {
	if (error != 'no_internet')
		return;
	log('интернет у провайдера появился');
	error = null;
	vpn.ok_since = time();
	refresh();
}

function accept_trial() {
	if (!vpn.trial)
		return;
	vpn.trial = false;
	accept(NEW_SUB);
}

function probe_result(ok) {
	if (ok) {
		vpn.fails = 0;
		internet_back();
		if (vpn.frozen) {
			vpn.next_probe = time() + 30;
			return;
		}
		error = null;
		intercept(true);
		vpn.next_probe = time() + (vpn.up ? 15 : 5);
		return;
	}
	vpn.fails++;
	vpn.next_probe = time() + (vpn.up || vpn.fails < 3 ? 3 : 15);
	if (vpn.fails < 3)
		return;
	let started = vpn.started;
	direct((wan) => {
		if (!vpn.running || vpn.started != started || !vpn.fails)
			return;
		if (!wan)
			return no_internet();
		internet_back();
		error = 'servers';
		intercept(false, 'серверы не отвечают');
		if (vpn.trial && time() - vpn.ok_since > 40)
			trial_failed();
	});
}

// Некоторые соединения замирают после ~90 КБ, короткая проба этого не видит. Качаем 150 КБ.
function big_get(through, cb) {
	request({ url: opt.big, proxy: through ? 'http://127.0.0.1:' + PORT_PROBE : null, timeout: 25, enough: 153600
	}, (err, r) => cb(!err && r.got >= 102400));
}

// Короткий запрос через VPN: cb(ok, мс)
function small_get(cb) {
	request({ url: vpn.meta?.probe ?? 'http://www.gstatic.com/generate_204', proxy: 'http://127.0.0.1:' + PORT_PROBE, timeout: 6, max: 65536 },
		(err, r) => { let ok = !err && r.status >= 200 && r.status < 400; cb(ok, ok ? r.ms : null); });
}

function big_check() {
	if (vpn.big_busy)
		return;
	if (!full(opt.big, /^http:\/\/[^\/]+\//s)) {
		vpn.checked = true;
		vpn.big_at = time() + 6 * 3600;
		return accept_trial();
	}
	vpn.big_busy = true;
	let started = vpn.started;
	let same = () => vpn.running && vpn.started == started;
	let done = (sec) => {
		vpn.big_busy = false;
		if (same())
			vpn.big_at = time() + sec;
	};
	big_get(true, (ok) => {
		if (!same())
			return done(0);
		if (ok) {
			vpn.big_fails = 0;
			vpn.checked = true;
			accept_trial();
			if (vpn.frozen) {
				vpn.frozen = false;
				vpn.next_probe = 0;
			}
			return done(jitter(6 * 3600));
		}
		if (++vpn.big_fails < 2)
			return done(15);
		// Второй раз подряд: сравниваем с прямой загрузкой
		big_get(false, (plain) => {
			if (!same())
				return done(0);
			vpn.big_fails = 0;
			if (error == 'no_internet')
				return done(60);
			if (!plain) {
				vpn.checked = true;
				accept_trial();
				return done(1800);
			}
			// Короткие запросы тоже не проходят: сервер недоступен, это решает обычная проба
			small_get((ok) => {
				if (!same())
					return done(0);
				if (!ok) {
					vpn.frozen = false;
					vpn.next_probe = 0;
					return done(15);
				}
				done(300);
				if (vpn.trial)
					return trial_failed();
				if (!vpn.frozen)
					log('соединение через сервер замирает на больших загрузках');
				vpn.frozen = true;
				error = 'servers';
				intercept(false, 'загрузки обрываются');
			});
		});
	});
}

function probe() {
	if (vpn.probing)
		return;
	vpn.probing = true;
	let started = vpn.started;
	small_get((ok, ms) => {
		vpn.probing = false;
		if (!vpn.running || vpn.started != started)
			return;
		vpn.delay = ok ? ms : null;
		probe_result(ok);
	});
}

function tick() {
	vpn.want = opt.enabled && linked() && sub_ok() && (fs.access(SUB) || vpn.trial || fs.access(NEW_SUB) || fs.access(NEXT_SUB));
	if (!vpn.want) {
		if (vpn.up)
			intercept(false, 'выключено');
		if (vpn.running)
			xray_stop();
		postpone();
		return;
	}
	// Новая подписка ждёт, пока идёт проба или обновление
	if (!vpn.preparing && !vpn.trial && !updating && fs.access(NEXT_SUB)) {
		if (read(NEXT_SUB) === read(SUB))
			fs.unlink(NEXT_SUB);
		else {
			fs.rename(NEXT_SUB, NEW_SUB);
			return prepare(NEW_SUB, true);
		}
	}
	if (!vpn.running) {
		let path = fs.access(SUB) ? SUB : NEW_SUB;
		if (!vpn.preparing && time() >= vpn.retry_at && fs.access(path))
			prepare(path, path != SUB);
		return;
	}
	if (vpn.reselect && !vpn.preparing && !vpn.trial) {
		vpn.reselect = false;
		return prepare(SUB, false);
	}
	let pid = xray_pid();
	if (!pid)
		return xray_died();
	if (pid != vpn.pid) {
		vpn.pid = pid;
		// При нехватке памяти ядро закроет Xray первым
		// pid песочницы, Xray её потомок
		for (let p in [ '' + pid, ...split(trim(output(`pgrep -P ${pid}`) ?? ''), '\n') ])
			if (length(p))
				fs.writefile(`/proc/${p}/oom_score_adj`, '500');
	}
	let lan = lan_devices();
	if (vpn.up && (!net.check() || length(lan) && sprintf('%J', lan) != vpn.devices)) {
		vpn.up = false;
		intercept(true, 'сеть роутера изменилась');
	}
	// Сменились DNS или IPv6 провайдера
	let up = uplink();
	if (up.route && !vpn.trial && !updating && wan_key(up) != vpn.wan)
		prepare(SUB, false);
	// Серверы недоступны: обновить их адреса и подписку
	if (error != 'servers')
		vpn.heal_at = time() + 60;
	else if (time() >= vpn.heal_at && !vpn.trial && !updating) {
		vpn.heal_at = time() + HEAL;
		prepare(SUB, false);
		refresh();
	}
	if (time() >= vpn.next_probe)
		probe();
	if ((vpn.up || vpn.frozen) && time() >= vpn.big_at)
		big_check();
}

kick = () => later(0, tick);

let testing = null, test_process;   // { kind, names }

function stop_test() {
	if (test_process)
		run('kill', '' + test_process.pid());
}

// Повторить подписку, которая не дала связи
function retry_sub() {
	if (fs.unlink(BAD_SUB))
		refresh();
}

function forget() {
	intercept(false, 'отвязан');
	xray_stop();
	vpn.gen++;
	stop_test();
	for (let f in [ RESULTS, SUB, SUB + '.new', NEW_SUB, NEXT_SUB, BAD_SUB, ETC + '/hosts.json',
			RUN + '/xray.json', RUN + '/next.json', RUN + '/next.meta', RUN + '/test.log', RUN + '/prepare.json' ])
		fs.unlink(f);
	st = { update: st.update };
	save();
	error = null;
	vpn.trial = false;
	vpn.rename = null;
	vpn.reselect = false;
	vpn.crashes = 0;
	vpn.retry_at = 0;
}

function schedule_config(sec) {
	config_timer?.cancel();
	config_timer = uloop.timer(jitter(sec) * 1000, () => refresh());
}

// again: через сколько секунд повторить
function take(r, again) {
	let was = st.sub?.status;
	if (r.status == 'offline' || r.status == 'bad') {
		log('подписка: %s, работаем на прежнем конфиге', r.status);
		return schedule_config(fs.access(SUB) ? 300 : 30);
	}
	// Панель может ответить так при сбое, поэтому ждём трёх ответов подряд
	if (r.status == 'gone' && was == 'active' && ++gone < 3)
		return schedule_config(120);
	gone = 0;
	st.sub = { ...(st.sub ?? {}), status: r.status, expires_at: r.expires_at ?? st.sub?.expires_at, left: r.left, at: time() };
	save();
	if (r.status != was)
		log('подписка: %s', r.status);
	schedule_config(r.status == 'active' ? again : 600);
	kick();
	if (r.status != 'active' || (vpn.trial || vpn.preparing || !fs.access(SUB)) && r.body === read(NEW_SUB))
		return;
	// Недавно не дала связи. Если прежние серверы тоже недоступны, пробуем снова
	let bad = fs.stat(BAD_SUB);
	if (bad && error != 'servers' && time() - bad.mtime < BAD_FOR && r.body === read(BAD_SUB))
		return;
	write(NEXT_SUB, r.body);
}

refresh = function() {
	let url = st.url;
	if (url)
		subs.fetch(url, opt.agent, dev, 60, (r) => {
			if (st.url === url)
				take(r, max(1, min(r.hours || 6, 12)) * 3600);
		});
};

// Ссылка сохраняется только после годного ответа
function set_link(url, reply) {
	url = subs.clean_url(url);
	if (!url)
		return reply({ ok: false, error: 'link' });
	// LuCI ждёт ответа 20 секунд
	subs.fetch(url, opt.agent, dev, 18, (r) => {
		if (r.status != 'active')
			return reply({ ok: false, error: r.status });
		if (linked() && st.url != url)
			forget();
		st = { ...st, url, server: st.url == url ? st.server : null, sub: { status: 'active', expires_at: r.expires_at, left: r.left } };
		save();
		error = null;
		log('роутер подключён по ссылке');
		take(r, max(1, min(r.hours || 6, 12)) * 3600);
		reply({ ok: true });
	});
}

function finish_update() {
	let r = parse(read(ETC + '/update.json') ?? '');
	if (!r)
		return;
	fs.unlink(ETC + '/update.json');
	st.update = { version: r.version, result: r.result, reason: r.reason, at: time() };
	log('обновление Xray %s: %s %s', r.version ?? '', r.result, r.reason ?? '');
	save();
}

function update_running() {
	return !!bus.call('service', 'list', { name: 'aproxy-roof-update' })?.['aproxy-roof-update']?.instances?.update?.running;
}

function update_done() {
	updating = null;
	finish_update();
	kick();
}

// Кнопка на странице, работу делает update.uc
function start_update() {
	if (updating && !update_running())
		update_done();
	if (updating || testing || vpn.trial || vpn.preparing)
		return { ok: false, error: 'busy' };
	let d = UPDATE;
	run('rm', '-rf', d);
	if (!fs.mkdir(d, 0700) || run('cp', SHARE + '/update.uc', d + '/') != 0 || !write(d + '/job.json', sprintf('%J', { was_up: vpn.up }))) {
		log('обновление не запустилось: нет места в памяти?');
		return { ok: false, error: 'other' };
	}
	updating = time();
	bus.call('service', 'set', { name: 'aproxy-roof-update', instances: { update: {
		command: [ '/usr/bin/ucode', d + '/update.uc' ], stdout: true, stderr: true } } });
	return { ok: true };
}

function state() {
	if (!linked())
		return 'unlinked';
	if (st.sub && !sub_ok())
		return st.sub.status;
	if (!opt.enabled)
		return 'off';
	if (error == 'no_internet')
		return 'no_internet';
	if (vpn.up)
		return 'on';
	let end = parse_time(st.sub?.expires_at);
	if (end && end <= time())
		return 'expired';
	return error in [ 'servers', 'xray', 'config', 'net' ] ? 'direct' : 'starting';
}

function set_enabled(on) {
	cfg.load('aproxy-roof');
	cfg.set('aproxy-roof', 'main', 'enabled', on ? '1' : '0');
	cfg.commit('aproxy-roof');
	opt.enabled = on;
	vpn.crashes = 0;
	vpn.retry_at = 0;
	error = null;
	if (on)
		retry_sub();
	tick();
}

function list_servers() {
	return servers(parse_sub(read(SUB)));
}

function choose(name) {
	let list = list_servers();
	// Первый в подписке это автовыбор
	if (name == '' || list[0]?.auto && name == list[0].name)
		name = null;
	else if (!length(filter(list, (s) => s.name == name)))
		return { ok: false, error: 'server' };
	if (name == st.server)
		return { ok: true };
	st.server = name;
	save();
	error = null;
	vpn.crashes = 0;
	vpn.retry_at = 0;
	log('сервер: %s', name ? 'выбран вручную' : 'автовыбор');
	// Прежний конфиг работает, пока готовится новый
	vpn.reselect = vpn.running || vpn.preparing;
	retry_sub();
	kick();
	return { ok: true };
}

// names пуст: все серверы. '@direct' и '@vpn': напрямую и через текущий сервер
function start_test(kind, names) {
	if (testing || updating || !linked() || !fs.access(SUB))
		return { ok: false, error: 'busy' };
	let list = list_servers(), known = [ ...map(filter(list, (s, i) => i || !s.auto), (s) => s.name), ...(kind == 'speed' ? [ '@direct', '@vpn' ] : []) ];
	names = length(names) ? filter(names, (n) => n in known) : filter(known, (n) => kind == 'ping');
	if (!vpn.up)
		names = filter(names, (n) => n != '@vpn');
	if (!(kind in [ 'ping', 'speed' ]) || !length(names))
		return { ok: false, error: 'server' };
	let up = uplink();
	write(RUN + '/test.json', sprintf('%J', { kind, names: slice(names, 0, 64), sub: SUB, resolvers: up.dns, ipv6: up.ipv6,
		direct_url: opt.big, speed_url: opt.speed }));
	if (!net.guard(up.dns))
		return { ok: false, error: 'other' };
	let gen = vpn.gen;
	testing = { kind, names };
	test_process = uloop.process('/usr/bin/ucode', [ SHARE + '/test.uc' ], {}, () => {
		testing = test_process = null;
		bus.call('service', 'delete', { name: 'aproxy-roof-test' });
		for (let f in [ '/test.json', '/test-xray.json' ])
			fs.unlink(RUN + f);
		if (vpn.gen != gen)
			fs.unlink(RESULTS);
	});
	return { ok: true };
}

// Версия из базы apk. При установке служба стартует раньше, чем apk её запишет, поэтому следим за изменением файла
function xray_version() {
	const DB = '/lib/apk/db/installed';
	let s = fs.stat(DB), key = `${s?.inode}-${s?.mtime}-${s?.size}`;
	if (key != xray.key)
		xray = { key, version: match(read(DB) ?? '', /(^|\n)P:xray-core\nV:([0-9]+\.[0-9]+\.[0-9]+)/)?.[2] };
	return xray.version ?? '';
}

// Меняется вместе со списком серверов и результатами
function revision() {
	return join('.', map([ SUB, RESULTS ], (f) => { let s = fs.stat(f); return s ? `${s.inode}-${s.mtime}-${s.size}` : '0'; }));
}

// LuCI добавляет номер сеанса, а ubus отвергает неизвестные поля
const PAGE = { ubus_rpc_session: '' };

bus.publish('aproxy-roof', {
	status: { args: PAGE, call: (req) => req.reply({
		state: state(), enabled: opt.enabled, linked: linked(), error,
		expires_at: st.sub?.expires_at, traffic_left: st.sub?.left, checked: vpn.checked,
		server: st.server, delay: vpn.up ? vpn.delay : null, switching: !!vpn.reselect || vpn.preparing, sub_at: st.sub?.at, testing: testing != null, revision: revision(),
		version: line(SHARE + '/version'), xray_version: xray_version(), update: st.update, updating: !!updating
	}) },
	set_link: { args: { ...PAGE, url: '' }, call: (req) => { req.defer(); set_link(req.args.url, (r) => req.reply(r)); } },
	servers: { args: PAGE, call: (req) => req.reply({ servers: list_servers(), selected: st.server, results: parse(read(RESULTS) ?? '') ?? {}, testing }) },
	choose: { args: { ...PAGE, name: '' }, call: (req) => req.reply(choose(req.args.name ?? '')) },
	test: { args: { ...PAGE, kind: '', names: [] }, call: (req) => req.reply(start_test(req.args.kind, req.args.names ?? [])) },
	refresh: { args: PAGE, call: (req) => { fs.unlink(BAD_SUB); refresh(); req.reply({ ok: true }); } },
	unlink: { args: PAGE, call: (req) => { forget(); req.reply({ ok: true }); } },
	set_enabled: { args: { ...PAGE, enabled: true }, call: (req) => { set_enabled(!!req.args.enabled); req.reply({ ok: true }); } },
	update: { args: PAGE, call: (req) => req.reply(start_update()) },
	// только для root
	restart_xray: { args: {}, call: (req) => {
		if (vpn.running) {
			intercept(false, 'перезапуск Xray');
			xray_stop();
			postpone();
		}
		vpn.crashes = 0;
		vpn.retry_at = 0;
		kick();
		req.reply({ ok: true });
	} },
	update_done: { args: {}, call: (req) => { update_done(); req.reply({ ok: true }); } }
});

let events = bus.subscriber((n) => {
	let d = n.data;
	if (d?.service == 'aproxy-roof-xray' && n.type in [ 'instance.stop', 'instance.fail' ] && !xray_pid())
		xray_died();
	// update.uc завершился без результата
	if (d?.service == 'aproxy-roof-update' && n.type in [ 'instance.stop', 'instance.fail' ] && updating && !update_running())
		update_done();
});
events.subscribe('service');

uloop.signal('SIGTERM', () => uloop.end());
uloop.signal('SIGHUP', () => { load_options(); vpn.retry_at = 0; vpn.crashes = 0; tick(); });

load_options();
load_device();
// Остатки прошлого запуска
net.down();
xray_stop();
bus.call('service', 'delete', { name: 'aproxy-roof-test' });
finish_update();
updating = update_running() ? time() : null;

let loop = uloop.interval(TICK, tick);
kick();
if (linked())
	config_timer = uloop.timer(3000, () => refresh());
log('служба запущена, версия %s', line(SHARE + '/version'));
uloop.run();
net.down();
xray_stop();
net.flush_dns();
