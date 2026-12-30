// Служба Aproxy Roof. При любой ошибке перехват снимается, трафик идёт напрямую.
'use strict';

import * as fs from 'fs';
import * as uloop from 'uloop';
import * as ubus from 'ubus';
import * as uci from 'uci';
import { request, later } from 'aproxy-roof.http';
import * as net from 'aproxy-roof.net';
import * as subs from 'aproxy-roof.sub';
import { PORT_PROBE, PORT_VIA, servers, find } from 'aproxy-roof.xconf';
import { TUNNELS, add as tunnel_add, remove as tunnel_remove } from 'aproxy-roof.tunnel';
import { ENGINES, instance, installed, release, sweep } from 'aproxy-roof.engine';
import { ACTIONS, FAILS, REST, parse_item, list_name, list_url, file as list_file, STOCK } from 'aproxy-roof.rules';
import { ETC, RUN, SHARE, GEO, log, read, write, line, parse, parse_sub, full, is_host, run, output,
	parse_time, jitter, matcher, log_warn, log_info, log_level, LOG_LEVELS } from 'aproxy-roof.util';

const STATE = ETC + '/state.json', SUB = ETC + '/sub.json', BAD_SUB = RUN + '/sub.bad', NEW_SUB = RUN + '/sub.new', NEXT_SUB = RUN + '/sub.next', RESULTS = RUN + '/results.json';
const TICK = 5000;
const BACKOFF = [ 2, 5, 15, 60, 300 ];
const BAD_FOR = 1800;                  // с, не пробовать повторно подписку, которая не дала связи
const HEAL = 600;                      // с, через сколько снова перебрать серверы, если не отвечает ни один. Дальше реже, до часа
const BACK = 300;                      // с, через сколько проверить выбранный сервер, если работает другой
const STALL = 1800;                    // с, не возвращаться на сервер, где замирают загрузки
const HOLD = 30;                       // с, на столько закрыт интернет при перезапуске ядра, если правило требует «закрыть»
const LISTS = ETC + '/lists.json', WEEK = 604800;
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
	big_at: 0, big_fails: 0, big_busy: false,
	big_since: 0, lost_at: 0,    // начало большой проверки; последняя неудача короткой
	// Серверы не отвечают
	down: false, oks: 0,
	queue: [], settled: false,   // что ещё попробовать; перебор закончен
	temp: null,        // { name }: временно вместо выбранного, name null это автовыбор
	stalled: {},       // сервер: до какого времени его не трогать
	reserve: false,    // работает запасной конфиг: правила действуют, VPN заменён
	no_reserve: false, // запасной конфиг не принят
	off: false,        // работает конфиг выключенного VPN: его сайты закрыты, остальное у провайдера
	heal_wait: HEAL, back_at: 0, back_wait: BACK, back_done: 0,
	hold: 0, net_id: null
};
// Выход прямого маршрута
let via = { key: null, info: null, ok: false, fails: 0, next: 0, busy: false, gen: 0 };
// Загрузка списков и sing-box
let lists = parse(read(LISTS) ?? '') ?? {}, loading = null, part = null, lists_retry = 0, core = null, born = time();
let error = null, gone = 0, updating = null, config_timer, xray = {};

// в ucode функция должна быть объявлена до использования
let trial_failed, refresh, kick, start_test, list_servers;

function save() {
	if (!write(STATE, sprintf('%J', st)))
		log_warn('state.json: write failed, no space left?');
}

let is_mac = (s) => full(s, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/s);

const CLOUDFLARE = 'http://speed.cloudflare.com/__down?bytes=25000000';

// Страна из настроек Wi-Fi. Если её нет, судим по языку веб-интерфейса
function in_russia() {
	let u = uci.cursor(), land;
	u.foreach('wireless', 'wifi-device', (s) => { land ??= s.country; });
	return land ? uc(land) == 'RU' : u.get('luci', 'main', 'lang') == 'ru';
}

function load_options() {
	cfg.unload('aproxy-roof');
	cfg.load('aproxy-roof');
	let g = (k, d) => cfg.get('aproxy-roof', 'main', k) ?? d;
	let nets = g('network', [ 'lan' ]);
	let own = [], sources = [], ports = g('direct_port', []), macs = (k) => { let l = g(k, []); return filter(map(type(l) == 'array' ? l : [ l ], lc), is_mac); }, skip = macs('skip_device');
	cfg.foreach('aproxy-roof', 'rule', (s) => {
		let items = s.item ?? [];
		if (s.action in ACTIONS)
			push(own, { name: s.name ?? '', action: s.action, on_fail: s.action == 'vpn' && s.on_fail in FAILS ? s.on_fail : null, enabled: s.enabled != '0', items: type(items) == 'array' ? items : [ items ] });
	});
	cfg.foreach('aproxy-roof', 'list', (s) => {
		if (list_name(s.name) && list_url(s.url))
			push(sources, { name: s.name, url: s.url });
	});
	opt = {
		engine: g('engine', 'xray') in ENGINES ? g('engine', 'xray') : 'xray',
		via: g('direct_interface', null),
		// Запасные порты сервера WireGuard и AmneziaWG
		ports: filter(map(type(ports) == 'array' ? ports : [ ports ], (p) => int(p)), (p) => p > 0 && p < 65536),
		rest: g('rest', 'sub') in REST ? g('rest', 'sub') : 'sub',
		rules: own, lists: sources,
		// MAC устройств, которые идут мимо VPN
		exclude: g('auto_exclude', ''), log: g('log_level', 'warning') in LOG_LEVELS ? g('log_level', 'warning') : 'warning', on_fail: g('on_fail', 'direct'),
		// skip: через провайдера, skip_via: через прямой маршрут, out: все вместе
		skip, skip_via: filter(macs('direct_device'), (m) => !(m in skip)), out: uniq([ ...skip, ...macs('direct_device') ]),
		dns: g('dns', 'provider'),
		// Не заменять выбранный сервер другим
		keep: g('keep_server', '0') == '1',
		enabled: g('enabled', '1') == '1',
		// Файл больше 150 КБ по http://, доступный напрямую и через VPN
		big: g('check_url', in_russia() ? 'http://mirror.yandex.ru/debian/dists/stable/main/Contents-all.gz' : CLOUDFLARE),
		// Файл для замера скорости через VPN
		speed: g('speed_url', CLOUDFLARE),
		agent: g('sub_agent', 'AproxyRoof/' + line(SHARE + '/version')),
		networks: type(nets) == 'array' ? nets : split(nets, /\s+/)
	};
	log_level(opt.log);
}

// Номер из MAC встроенного порта: после переустановки он тот же.
// Порты USB и MAC, заданный вручную или случайный, не подходят
function new_hwid() {
	let macs = [];
	for (let d in fs.glob('/sys/class/net/*')) {
		let mac = line(d + '/address'), path = fs.readlink(d + '/device') ? fs.realpath(d + '/device') : null;
		if (path && !match(path, /\/usb[0-9]/) && line(d + '/addr_assign_type') == '0' && full(mac, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/s) && mac != '00:00:00:00:00:00')
			push(macs, mac);
	}
	let sum = length(macs) ? substr(output(`echo -n 'aproxy-roof ${sort(macs)[0]}' | sha256sum`) ?? '', 0, 32) : '';
	return 'aproxy-roof-' + (full(sum, /^[0-9a-f]{32}$/s) ? sum : replace(line('/proc/sys/kernel/random/uuid'), /-/g, ''));
}

function load_device() {
	let b = bus.call('system', 'board') ?? {};
	// Номер устройства. Без версии: с новым номером роутер занял бы ещё одно место в подписке
	if (!full(line(ETC + '/hwid'), /^[a-zA-Z0-9-]{16,64}$/s))
		write(ETC + '/hwid', new_hwid() + '\n');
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

// Интерфейс для прямого трафика: { dev, gw4, gw6, v6 }, null: не выбран или выключен
function via_info(all, name) {
	if (!name || name in opt.networks)
		return null;
	let it = filter(all, (i) => i.interface == name && i.up)[0], dev = it?.l3_device;
	if (!full(dev, /^[A-Za-z0-9_.@-]{1,15}$/s))
		return null;
	let out = { dev, tool: { wireguard: 'wg', amneziawg: 'awg' }[it.proto], gw4: null, gw6: null, v6: false };
	// IPv6 того же провайдера обычно отдельный интерфейс на том же устройстве
	for (let i in filter(all, (i) => i.up && i.l3_device == dev)) {
		if (length(filter(i['ipv6-address'] ?? [], (a) => !match(a.address, /^fe80/i))) || length(i['ipv6-prefix-assignment']))
			out.v6 = true;
		for (let r in [ ...(i.route ?? []), ...(i.inactive?.route ?? []) ])
			if (r.mask == 0 && iptoarr(r.nexthop) && !(r.nexthop in [ '0.0.0.0', '::' ]))
				out[index(r.nexthop, ':') < 0 ? 'gw4' : 'gw6'] ??= r.nexthop;
	}
	return out;
}

// Адрес dnscrypt-proxy2 на роутере, порт только 53: другие закрыты для ядра
function dnscrypt() {
	return match(read('/etc/dnscrypt-proxy2/dnscrypt-proxy.toml') ?? '', /(^|\n)[ \t]*listen_addresses[ \t]*=[ \t]*\[[ \t]*['"]([0-9.]+):53['"]/)?.[2];
}

function uplink() {
	let dns = [], ipv6 = false, route = false, ids = [], all = interfaces(), out = via_info(all, opt.via), spare = [];
	for (let i in all) {
		if (!i.up || i.interface in opt.networks)
			continue;
		// Спрашиваем DNS провайдера, а не того, кто за этим выходом
		push(out && i.l3_device == out.dev ? spare : dns, ...(i['dns-server'] ?? []));
		for (let r in i.route ?? [])
			if (r.mask == 0 && r.target in [ '::', '0.0.0.0' ]) {
				route = true;
				if (r.target == '0.0.0.0' && !(out && i.l3_device == out.dev))
					push(ids, [ i.l3_device, line(`/sys/class/net/${i.l3_device}/ifindex`), map(i['ipv4-address'] ?? [], (a) => a.address) ]);
				if (r.target == '::')
					ipv6 = true;
			}
	}
	// nslookup не принимает link-local без интерфейса
	if (out)
		ipv6 = out.v6;
	dns = filter(length(dns) ? dns : spare, (a) => iptoarr(a) && !match(a, /^fe80/i));
	// dnscrypt первым, провайдер про запас
	let safe = opt.dns == 'dnscrypt' ? dnscrypt() : null;
	return { dns: uniq(safe ? [ safe, ...dns ] : dns), ipv6, route, id: length(ids) ? sprintf('%J', ids) : null };
}

// При изменении конфиг готовится заново
let wan_key = (up) => sprintf('%J', [ up.dns, up.ipv6, net.has6() ]);

let blocked = null, cut = null, spare = null;   // с чем поставлен запрет, null: его нет; запасное подключение

// «Если VPN не работает»: direct, block или via:интерфейс
let spare_name = () => index(opt.on_fail, 'via:') == 0 ? substr(opt.on_fail, 4) : null;

let rules_on = () => length(filter(opt.rules, (r) => r.enabled)) > 0;
// Есть правило, которое без VPN должно быть закрыто
let strict = () => opt.on_fail != 'block' && length(filter(opt.rules, (r) => r.enabled && r.on_fail == 'block')) > 0;
// VPN выключен кнопкой, но эти правила «Через VPN» велено закрывать: ядро остаётся работать только ради них
let shut_rule = (r) => r.enabled && r.action == 'vpn' && (r.on_fail ?? opt.on_fail) == 'block';
let shut = () => linked() && fs.access(SUB) && length(filter(opt.rules, shut_rule)) > 0;
let effective = () => vpn.temp ? vpn.temp.name : st.server;

function calm() {
	vpn.down = vpn.settled = false;
	vpn.temp = null;
	vpn.queue = [];
	vpn.stalled = {};
	vpn.oks = 0;
	vpn.back_wait = BACK;
}

// Закрыть интернет или пустить через запасное подключение. Запрет стоит и при работающем VPN, на случай остановки Xray
function block_sync() {
	let held = !vpn.up && time() < vpn.hold, inside = vpn.up && vpn.reserve;
	let d = (opt.enabled ? opt.on_fail != 'direct' || held : (opt.on_fail == 'block' || held) && shut()) && linked() ? lan_devices() : [], own = vpn.up ? vpn.meta?.own ?? [] : [];
	let to = length(d) && !held && (!vpn.up || inside) ? via_info(interfaces(), spare_name()) : null, closed = inside && !to && !!spare_name();
	let key = length(d) ? sprintf('%J', [ d, opt.out, vpn.up, own, to, closed ]) : null;
	if (key === blocked && (!key || net.blocking(to)))
		return;
	let was = spare;
	spare = to ? spare_name() : null;
	if (!key)
		net.unblock();
	else if (to && !net.block(d, opt.out, vpn.up, own, to)) {
		log_warn('fallback via %s (dev %s): nft rejected the ruleset, blocking instead', spare, to.dev);
		spare = null;
	}
	if (key && !spare && !net.block(d, opt.out, vpn.up, own, null, closed)) {
		log_warn('kill switch: nft rejected the ruleset, retrying');
		// Прежний запрет остаётся, на следующем шаге новая попытка
		key = '';
	}
	// Запрет поставлен или изменился список устройств без VPN
	let now = key ? sprintf('%J', [ d, opt.out ]) : null;
	if (now && now != cut)
		net.cut_offloaded();
	cut = now;
	if (key && !held && (!vpn.up || inside) && was != spare)
		log(to && spare ? `fallback: forwarding LAN via ${spare} (dev ${to.dev}, table 893)` : `fallback: ${spare_name() ?? 'none'} is down, LAN is blocked`);
	blocked = key;
}

function intercept(on, why) {
	if (on == vpn.up)
		return;
	if (on) {
		let d = lan_devices();
		vpn.devices = sprintf('%J', [ d, opt.out ]);
		if (!length(d) || !net.guard(uplink().dns) || !net.up(d, vpn.meta?.own ?? [], opt.out)) {
			net.down();
			error = 'net';
			return;
		}
	}
	vpn.up = on;
	if (on)
		vpn.hold = 0;
	block_sync();
	if (!on)
		net.down();
	net.flush_dns();
	log('LAN traffic: %s%s', on ? vpn.off ? 'VPN is off, its websites are blocked' : vpn.reserve ? 'rules only' : 'VPN' : spare ? 'fallback via ' + spare : blocked ? 'blocked' : 'direct', why ? ' (' + why + ')' : '');
}

// Снять перехват на время перезапуска ядра. Без ядра сайты не различить,
// поэтому при правиле «закрыть» закрываем всё, но ненадолго
function pause(why) {
	if (vpn.up && strict())
		vpn.hold = time() + HOLD;
	intercept(false, why);
}

// sing-box выбран, но ещё не скачан: пока работает Xray
let engine = () => opt.engine == 'sing-box' && installed() != null ? 'sing-box' : 'xray';
let conf = (e) => RUN + '/' + (e ?? engine()) + '.json';
let engine_name = () => vpn.engine == 'sing-box' ? 'sing-box' : 'Xray';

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
	vpn.checked = false;
	// Перебрали всё, загрузки замирают: ждём большой проверки
	vpn.frozen = vpn.down && vpn.settled && !!vpn.stalled[effective() ?? ''];
	vpn.delay = null;
	vpn.big_fails = 0;
	vpn.big_at = time() + 10;
	sweep(conf(vpn.engine), RUN + '/next.json');
	let run_as = instance(vpn.engine, conf(vpn.engine), mem_limit()), mount = run_as.mount;
	delete run_as.mount;
	bus.call('service', 'set', {
		name: 'aproxy-roof-xray',
		instances: { xray: {
			...run_as,
			// capabilities в procd работают только вместе с jail
			// NET_ADMIN для tproxy, NET_BIND_SERVICE для UDP-ответов с портов 53 и 443
			jail: { name: 'aproxy-roof-xray', ronly: true, requirejail: true, mount },
			limits: { nofile: '16384 16384' }, stdout: true, stderr: true
		} }
	});
	vpn.running = true;
	log('%s: starting, server %s, memory limit %d MiB', engine_name(), st.server ?? 'auto', mem_limit());
}

function xray_pid() {
	return bus.call('service', 'list', { name: 'aproxy-roof-xray' })?.['aproxy-roof-xray']?.instances?.xray?.pid;
}

function xray_died() {
	if (!vpn.running)
		return;
	pause(engine_name() + ' exited');
	xray_stop();
	if (time() - vpn.started > 600)
		vpn.crashes = 0;
	let wait = BACKOFF[min(vpn.crashes++, length(BACKOFF) - 1)];
	vpn.retry_at = time() + wait;
	error = 'xray';
	if (vpn.trial)
		trial_failed();
	else
		log_warn('%s exited after %d s, crash #%d, restart in %d s', engine_name(), time() - vpn.started, vpn.crashes, wait);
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
	if (trial)
		calm();
	let gen = vpn.gen, up = uplink(), core = engine(), force = vpn.force || core != vpn.engine;
	vpn.force = false;
	vpn.wan = wan_key(up);
	vpn.net_id = up.id ?? vpn.net_id;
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
					log_warn('selected server is gone from the subscription, switching to auto');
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
	if (vpn.temp)
		server = vpn.temp.name;
	let off = !opt.enabled, reserve = !off && vpn.down && !vpn.no_reserve && rules_on(), fail = reserve ? { direct: 'provider', block: 'block' }[opt.on_fail] ?? 'spare' : null, rules = filter(opt.rules, (r) => r.enabled);
	// Выключен: сайты VPN закрыты, всё остальное у провайдера
	if (off) {
		fail = 'provider';
		rules = map(rules, (r) => ({ ...r, action: shut_rule(r) ? 'block' : 'provider' }));
	}
	write(RUN + '/prepare.json', sprintf('%J', { sub: path, server, exclude: opt.exclude, resolvers: up.dns, ipv6: up.ipv6, no6: !net.has6(), own: uniq(own),
		engine: core, rest: off ? 'provider' : opt.rest, rules, lists: map(opt.lists, (l) => l.name), geo: st.sub?.geo, log: opt.log, fail }));
	let began = clock(true);
	uloop.process('/usr/bin/ucode', [ SHARE + '/prepare.uc' ], {}, (rc) => {
		vpn.preparing = false;
		let now = clock(true);
		log_info('config for %s: exit code %d, %d ms', core, rc, (now[0] - began[0]) * 1000 + (now[1] - began[1]) / 1000000);
		// За это время роутер отвязали или сменили ссылку
		if (vpn.gen != gen)
			return kick();
		// За это время VPN включили или выключили
		if (vpn.want && off == opt.enabled) {
			if (trial && !fs.access(NEXT_SUB))
				fs.rename(path, NEXT_SUB);
			vpn.reselect = vpn.running;
			return kick();
		}
		// Пока готовился запасной конфиг, сервер ответил: рабочее ядро не трогаем
		if (reserve && !vpn.down) {
			fs.unlink(RUN + '/next.json');
			vpn.reselect = vpn.running;
			return kick();
		}
		if (rc != 0) {
			log_warn('config for %s rejected, exit code %d%s', core, rc, trial ? ', new subscription' : '');
			if (off) {
				// Прежнее ядро ведёт через VPN, а он выключен
				pause('turned off');
				xray_stop();
				error = 'config';
				vpn.retry_at = time() + 300;
			} else if (trial) {
				write(BAD_SUB, read(path));
				if (!vpn.running || !vpn.up)
					error = 'config';
				if (fs.access(SUB))
					fs.unlink(path);
				else
					vpn.retry_at = time() + 300;
			} else if (reserve) {
				// Без запасного конфига: действует только общая настройка
				vpn.no_reserve = vpn.reselect = true;
				intercept(false, 'servers do not respond');
			} else if (vpn.temp) {
				vpn.temp = null;
				vpn.retry_at = 0;
				vpn.reselect = vpn.running;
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
		let same = !force && read(RUN + '/next.json') === read(conf(core));
		vpn.meta = parse(read(RUN + '/next.meta'));
		if (same && vpn.running) {
			fs.unlink(RUN + '/next.json');
			vpn.reserve = reserve;
			vpn.off = off;
			if (trial)
				accept(path);
			return;
		}
		if (!vpn.want)
			return trial ? accept(path) : null;
		if (vpn.up)
			pause('config change');
		xray_stop();
		fs.rename(RUN + '/next.json', conf(core));
		vpn.engine = core;
		vpn.reserve = reserve;
		vpn.off = off;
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
	log_warn('new config: no connectivity, rolling back to the previous subscription');
	intercept(false, 'config rollback');
	xray_stop();
	fs.unlink(conf(vpn.engine));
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
		log_warn('uplink: no internet, waiting');
	error = 'no_internet';
	vpn.fails = 0;
	vpn.ok_since = 0;
	vpn.next_probe = time() + 5;
	// Снимаем перехват, чтобы открывалась страница провайдера.
	// С правилом «закрыть» оставляем: иначе его сайты откроются напрямую, как только вернётся связь
	if (!strict())
		intercept(false, 'uplink has no internet');
}

function internet_back() {
	if (error != 'no_internet')
		return;
	log('uplink: internet is back');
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

// Чем заменить сервер, который не отвечает, по порядку. null: автовыбор
function others() {
	let all = list_servers(), main = st.server, now = effective(), out = [ main ];
	if (all[0]?.auto)
		push(out, null);
	else {
		let skip = length(opt.exclude) ? matcher(opt.exclude) : () => false, i = main == null ? 0 : index(map(all, (s) => s.name), main);
		push(out, ...slice(filter(map([ ...slice(all, i + 1), ...slice(all, 0, max(i, 0)) ], (s) => s.name), (n) => !skip(n)), 0, 3));
	}
	return opt.keep && main != null ? [] : filter(uniq(out), (n) => n !== now && !((vpn.stalled[n ?? ''] ?? 0) > time()));
}

let server_name = (n) => n ?? 'auto';

// Сервер не отвечает, а интернет есть. Соединение могло зависнуть внутри ядра, поэтому сначала
// перезапуск, потом другие серверы. Когда пробовать нечего, ждём с запасным конфигом
function servers_down(why) {
	error = 'servers';
	if (vpn.down && vpn.settled)
		return;
	let first = !vpn.down, stall = vpn.frozen;
	if (first) {
		vpn.down = true;
		vpn.oks = 0;
		vpn.queue = others();
		vpn.heal_at = time() + 60;
		vpn.heal_wait = HEAL;
		if (time() - vpn.back_done < 600)
			vpn.back_wait = min(vpn.back_wait * 2, 3600);
	}
	vpn.force = true;
	if (first && !stall && time() - vpn.started > 60)
		log_warn('server %s: %s, reconnecting', server_name(effective()), why);
	else if (length(vpn.queue)) {
		let next = shift(vpn.queue);
		log_warn('server %s: %s, trying %s', server_name(effective()), why, server_name(next));
		vpn.temp = next === st.server ? null : { name: next };
	} else {
		vpn.settled = true;
		vpn.temp = null;
		vpn.force = false;
	}
	if (vpn.no_reserve || !rules_on())
		intercept(false, why);
	vpn.reselect = true;
	kick();
}

// Сервер ответил
function servers_up() {
	log('server %s: connected', server_name(effective()));
	vpn.down = vpn.settled = false;
	vpn.queue = [];
	if (vpn.temp)
		vpn.back_at = time() + vpn.back_wait;
	if (vpn.reserve)
		vpn.reselect = true;
}

function probe_result(ok) {
	if (ok) {
		vpn.fails = 0;
		internet_back();
		if (vpn.frozen) {
			vpn.next_probe = time() + 30;
			return;
		}
		if (vpn.down) {
			// Возврат перезапускает ядро, поэтому одного ответа мало
			if (vpn.reserve && ++vpn.oks < 2) {
				vpn.next_probe = 0;
				return;
			}
			servers_up();
			if (vpn.reserve) {
				vpn.next_probe = time() + 5;
				return kick();
			}
		}
		error = null;
		intercept(true);
		vpn.next_probe = time() + (vpn.up ? 15 : 5);
		return;
	}
	vpn.fails++;
	vpn.lost_at = time();
	vpn.oks = 0;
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
		if (!vpn.trial)
			return servers_down('no response');
		error = 'servers';
		intercept(false, 'servers do not respond');
		if (time() - vpn.ok_since > 40)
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
	if (!vpn.big_fails)
		vpn.big_since = time();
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
				delete vpn.stalled[effective() ?? ''];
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
				// Связь пропадала во время проверки: загрузка оборвалась из-за этого, проверяем ещё раз
				if (!vpn.frozen && !vpn.trial && vpn.lost_at >= vpn.big_since)
					return done(15);
				done(300);
				if (vpn.trial)
					return trial_failed();
				if (!vpn.frozen)
					log_warn('server stalls on large downloads: small requests pass, %s does not, direct download is fine', opt.big);
				vpn.frozen = true;
				vpn.stalled[effective() ?? ''] = time() + STALL;
				servers_down('large downloads stall');
			});
		});
	});
}

// Xray с большими списками открывает порты не сразу
function listening() {
	if (vpn.ready_pid != vpn.pid && index(read('/proc/net/tcp') ?? '', sprintf(':%04X 00000000:0000 0A', PORT_VIA)) > 0)
		vpn.ready_pid = vpn.pid;
	return vpn.pid && vpn.ready_pid == vpn.pid;
}

function probe() {
	// Пока ядро читает списки, неответ ничего не значит
	if (vpn.probing || !listening() && time() - vpn.started < 60)
		return;
	vpn.probing = true;
	let started = vpn.started;
	small_get((ok, ms) => {
		vpn.probing = false;
		if (!vpn.running || vpn.started != started)
			return;
		vpn.delay = ok ? ms : null;
		log_info('probe via VPN: %s', ok ? ms + ' ms' : 'failed, ' + (vpn.fails + 1) + ' in a row');
		probe_result(ok);
	});
}

// Маршрут для выбранного интерфейса. Ядра не перезапускаются: метка на соединениях стоит всегда
function via_sync() {
	let info = opt.enabled && vpn.want && vpn.running ? via_info(interfaces(), opt.via) : null, lan = info && length(opt.skip_via) ? lan_devices() : [], key = info ? sprintf('%J', [ info, lan, opt.skip_via ]) : null;
	if (key == via.key && (!info || net.via_check(via.ok, info.dev, length(lan) ? opt.skip_via : [])))
		return;
	let changed = key != via.key;
	via.key = key;
	via.info = info;
	via.gen++;
	via.busy = false;
	let ready = net.via(info, lan, opt.skip_via) && !!info;
	if (changed) {
		via.ok = ready;
		via.fails = 0;
		via.next = 0;
		if (opt.via && opt.enabled && vpn.running)
			log('direct route: %s', ready ? sprintf('%s (dev %s, gw %s, ipv6 %s)', opt.via, info.dev, info.gw4 ?? 'none', info.v6 ? 'yes' : 'no') : 'uplink, ' + opt.via + ' is down');
	} else if (info) {
		log('direct route: %s was restarted, route restored', opt.via);
	}
	if (info)
		net.via_use(via.ok);
}

function via_switch(on) {
	via.ok = on;
	net.via_use(on);
	log('direct route: %s', on ? opt.via : 'uplink, ' + opt.via + ' does not respond');
	vpn.fails = 0;
	vpn.next_probe = 0;
	kick();
}

function via_port() {
	let port = via.info?.tool ? net.next_port(via.info.tool, via.info.dev, opt.ports) : null;
	if (port)
		log('direct route: %s endpoint port changed to %d', opt.via, port);
}

function via_probe() {
	if (via.busy || !via.info || time() < via.next || !listening())
		return;
	via.busy = true;
	let gen = via.gen;
	request({ url: vpn.meta?.probe ?? 'http://www.gstatic.com/generate_204', proxy: 'http://127.0.0.1:' + PORT_VIA, timeout: 6, max: 65536 }, (err, r) => {
		if (via.gen != gen)
			return;
		via.busy = false;
		log_info('probe via %s: %s', opt.via, err ?? 'HTTP ' + r.status);
		if (!err && r.status >= 200 && r.status < 400) {
			via.fails = 0;
			via.next = time() + 15;
			return via.ok ? null : via_switch(true);
		}
		via.next = time() + (via.ok ? 3 : length(opt.ports) ? 10 : 30);
		if (!via.ok)
			return via_port();
		if (++via.fails < 3)
			return;
		direct((wan) => {
			if (wan && via.gen == gen && via.ok && via.fails) {
				via_switch(false);
				via_port();
			}
		});
	});
}

// Чего не хватает, ставим сами. text: туннель, который создать после установки
function get_part(name, text) {
	if (part?.name || loading || updating)
		return { ok: false, error: 'busy' };
	part = { name, text };
	log('installing %s', name);
	bus.call('service', 'set', { name: 'aproxy-roof-part', instances: { load: {
		command: [ '/bin/sh', SHARE + '/component.sh', name ], user: 'root', group: vpn.up ? 'aproxy-roof' : 'root', stdout: false, stderr: true } } });
	return { ok: true, installing: name };
}

function part_tick() {
	if (!part?.name)
		return;
	let i = bus.call('service', 'list', { name: 'aproxy-roof-part' })?.['aproxy-roof-part']?.instances?.load;
	if (!i || i.running)
		return;
	let was = part;
	bus.call('service', 'delete', { name: 'aproxy-roof-part' });
	part = null;
	if (i.exit_code) {
		part = { error: { '3': 'no_space', '4': 'no_build' }['' + i.exit_code] ?? 'download', what: was.name };
		return log_warn('%s: install failed, exit code %d (%s)', was.name, i.exit_code, part.error);
	}
	log('%s: installed', was.name);
	if (was.text) {
		let r = tunnel_add(cfg, was.text);
		if (!r.ok)
			part = { error: 'other', what: was.name };
		else {
			part = { tunnel: r.name };
			bus.call('network', 'reload');
		}
	}
	kick();
}

// Интерфейс из файла .conf. Выбирает его пользователь, вместе с остальными настройками
function add_tunnel(text) {
	if (part?.name)
		return { ok: false, error: 'busy' };
	let r = tunnel_add(cfg, text);
	if (r.error in [ 'no_wg', 'no_awg' ])
		return get_part(substr(r.error, 3), text);
	if (r.ok)
		bus.call('network', 'reload');
	return r;
}

function del_tunnel(name) {
	cfg.unload('network');
	cfg.load('network');
	if (!tunnel_remove(cfg, name) || !cfg.commit('network'))
		return { ok: false, error: 'other' };
	bus.call('network', 'reload');
	if (opt.via == name || spare_name() == name) {
		cfg.unload('aproxy-roof');
		cfg.load('aproxy-roof');
		if (opt.via == name) {
			cfg.delete('aproxy-roof', 'main', 'direct_interface');
			cfg.delete('aproxy-roof', 'main', 'direct_port');
		}
		// Запасного больше нет: закрыть, а не пускать напрямую
		if (spare_name() == name)
			cfg.set('aproxy-roof', 'main', 'on_fail', 'block');
		cfg.commit('aproxy-roof');
		load_options();
		kick();
	}
	return { ok: true };
}

// Разделы geosite.dat и geoip.dat, которых нет в пакете или которые подписка берёт из своих файлов
function stock() {
	let base = line(SHARE + '/geo-url'), out = [];
	for (let name in STOCK) {
		let kind = split(name, '-')[1], need = vpn.meta?.need?.[name] ?? [];
		if (index(name, '_sub-') == 0) {
			if (length(need) && st.sub?.geo?.[kind])
				push(out, { name, url: st.sub.geo[kind], want: need });
			continue;
		}
		// Сначала смотрим в файле подписки
		let theirs = st.sub?.geo?.[kind] ? lists['_sub-' + kind] : { codes: [], at: 1 };
		need = filter(need, (c) => !(c in (theirs?.codes ?? [])));
		if (length(need) && (theirs?.at || theirs?.error))
			push(out, { name, url: `${base}/${kind}.dat`, want: need });
	}
	return out;
}

function wanted(name) {
	if (name in STOCK)
		return filter(stock(), (l) => l.name == name)[0]?.want ?? [];
	let out = [], names = map(opt.lists, (l) => l.name);
	for (let r in opt.rules)
		for (let s in r.items) {
			let i = parse_item(s, names);
			if (i?.kind == 'list' && i.value == name && i.code)
				push(out, i.code);
		}
	return sort(uniq(out));
}

function save_lists() {
	write(LISTS, sprintf('%J', lists));
}

// Чего не хватает или что устарело
function due(l) {
	let m = lists[l.name];
	return !m?.at || m.count && !fs.access(GEO + '/' + list_file(l.name, false)) && !fs.access(GEO + '/' + list_file(l.name, true)) || m.url != l.url || time() - m.at > WEEK || length(filter(wanted(l.name), (c) => !(c in m.want) && c in m.codes)) > 0;
}

function lists_running() {
	return !!bus.call('service', 'list', { name: 'aproxy-roof-lists' })?.['aproxy-roof-lists']?.instances?.load?.running;
}

function load_lists(all) {
	if (loading || updating)
		return false;
	let todo = map(filter([ ...opt.lists, ...stock() ], (l) => all && (!(l.name in STOCK) || index(l.name, '_sub-') == 0) || due(l)), (l) => ({ ...l, want: wanted(l.name) }));
	if (!length(todo) && !core?.wait)
		return false;
	loading = { names: map(todo, (l) => l.name), core: !!core?.wait };
	fs.unlink(RUN + '/lists.out');
	write(RUN + '/lists.json', sprintf('%J', { lists: todo, core: loading.core }));
	loading.lists = todo;
	bus.call('service', 'set', { name: 'aproxy-roof-lists', instances: { load: {
		command: [ '/usr/bin/ucode', SHARE + '/lists.uc' ], user: 'root', group: 'aproxy-roof', stdout: false, stderr: true } } });
	return true;
}

function lists_done() {
	let out = parse(read(RUN + '/lists.out') ?? '') ?? {}, was = loading, fresh = false;
	loading = null;
	bus.call('service', 'delete', { name: 'aproxy-roof-lists' });
	// За первым файлом может понадобиться второй: раздела нет у подписки, ищем в полном
	lists_retry = time() + 5;
	for (let l in was.lists) {
		let r = out[l.name] ?? { error: 'other' };
		if (r.error) {
			lists[l.name] = { ...(lists[l.name] ?? {}), error: r.error };
			lists_retry = time() + 1800;
			log_warn('list %s: %s', l.name, r.error);
		} else {
			// Файлы прежние и уже были в работе: перезапускать ядро незачем
			fresh = fresh || r.changed || !lists[l.name]?.at;
			lists[l.name] = { url: l.url, at: time(), count: r.count, codes: r.codes, want: r.want };
			log('list %s: loaded, %d entries', l.name, r.count ?? 0);
		}
	}
	if (length(was.lists))
		save_lists();
	if (was.core) {
		let r = out['@core'] ?? { error: 'other' };
		core = r.error ? { error: r.error } : null;
		log(r.error ? 'sing-box: install failed (%s)' : 'sing-box: installed', r.error ?? '');
		fresh = fresh || !r.error;
	}
	if (fresh) {
		vpn.force = true;
		vpn.reselect = vpn.running || vpn.preparing;
	}
	kick();
}

function lists_tick() {
	part_tick();
	if (loading) {
		if (!lists_running())
			lists_done();
		return;
	}
	for (let name in keys(lists))
		if (!length(filter([ ...opt.lists, ...stock() ], (l) => l.name == name)) && (vpn.meta?.need || !linked() || !(name in STOCK))) {
			delete lists[name];
			fs.unlink(GEO + '/' + list_file(name, false));
			fs.unlink(GEO + '/' + list_file(name, true));
			save_lists();
		}
	// Сначала даём подключиться VPN: без него источник может не открываться
	if (time() < lists_retry || vpn.want && !vpn.up && time() - born < 120)
		return;
	if (length(opt.lists) || length(stock()) || core?.wait)
		load_lists(false);
}

// Работает замена. Выбранный сервер проверяем отдельным процессом ядра, связь не прерывается
function back_check() {
	let name = st.server ?? list_servers()[0]?.name;
	vpn.back_at = time() + vpn.back_wait;
	if (name == null || (vpn.stalled[name] ?? vpn.stalled[st.server ?? ''] ?? 0) > time())
		return;
	let r = start_test('ping', [ name ], () => {
		let ms = parse(read(RESULTS) ?? '')?.[name]?.delay;
		if (!vpn.temp || vpn.down || (st.server ?? name) != name)
			return;
		if (!ms) {
			vpn.back_wait = min(vpn.back_wait * 2, 3600);
			vpn.back_at = time() + vpn.back_wait;
			return;
		}
		log('server %s responds again, switching back', name);
		vpn.temp = null;
		vpn.back_done = time();
		vpn.reselect = true;
		kick();
	});
	if (!r.ok)
		vpn.back_at = time() + 30;
}

let soon = false;

function tick() {
	block_sync();

	vpn.want = opt.enabled ? linked() && sub_ok() && (fs.access(SUB) || vpn.trial || fs.access(NEW_SUB) || fs.access(NEXT_SUB)) : shut();
	if (!vpn.want) {
		if (vpn.up)
			intercept(false, 'turned off');
		if (vpn.running)
			xray_stop();
		calm();
		postpone();
		via_sync();
		return;
	}
	if (!opt.enabled) {
		calm();
		postpone();
	}
	// Включили или выключили: ядру нужен другой конфиг
	if (vpn.running && !vpn.preparing && vpn.off == opt.enabled && time() >= vpn.retry_at)
		vpn.reselect = true;
	// Новая подписка ждёт, пока идёт проба или обновление
	if (opt.enabled && !vpn.preparing && !vpn.trial && !updating && fs.access(NEXT_SUB)) {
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
		log('%s: running, pid %d', engine_name(), pid);
		// При нехватке памяти ядро закроет Xray первым
		// pid песочницы, Xray её потомок
		for (let p in [ '' + pid, ...split(trim(output(`pgrep -P ${pid}`) ?? ''), '\n') ])
			if (length(p))
				fs.writefile(`/proc/${p}/oom_score_adj`, '500');
	}
	via_sync();
	via_probe();
	// Пока ядро запускается, смотрим чаще
	if (vpn.running && !listening() && !soon) {
		soon = true;
		later(1000, () => { soon = false; tick(); });
	}
	// Запасной конфиг: правила действуют и без серверов
	if (vpn.down && vpn.reserve && !vpn.up && listening() && error != 'no_internet')
		intercept(true);
	if (vpn.off && !opt.enabled && !vpn.up && listening())
		intercept(true);
	let lan = lan_devices();
	if (vpn.up && (!net.check() || length(lan) && sprintf('%J', [ lan, opt.out ]) != vpn.devices)) {
		vpn.up = false;
		intercept(true, 'router network changed');
	}
	// Сменились DNS или IPv6 провайдера
	let up = uplink();
	let moved = up.id && vpn.net_id && up.id != vpn.net_id;
	if (up.route && !vpn.trial && !updating && (moved || wan_key(up) != vpn.wan)) {
		// Провайдер переподключил: прежние соединения мертвы, а Hysteria сама этого не замечает
		if (moved) {
			log('uplink: reconnected, restarting %s', engine_name());
			vpn.force = true;
		}
		prepare(SUB, false);
	}
	// Дальше проверки серверов
	if (vpn.off || !opt.enabled)
		return;
	// Серверы недоступны: обновить их адреса и подписку
	if (vpn.down && vpn.settled && time() >= vpn.heal_at && (!vpn.frozen || length(others())) && !updating) {
		// Первый раз только узнаём адреса заново, дальше перебираем серверы ещё раз
		if (vpn.healed) {
			vpn.settled = false;
			vpn.queue = others();
			vpn.force = true;
		}
		vpn.healed = true;
		vpn.heal_at = time() + vpn.heal_wait;
		vpn.heal_wait = min(vpn.heal_wait * 2, 3600);
		vpn.reselect = true;
		refresh();
	}
	if (!vpn.down)
		vpn.healed = false;
	if (vpn.temp && vpn.up && !vpn.down && time() >= vpn.back_at && !vpn.reselect && !vpn.preparing)
		back_check();
	if (time() >= vpn.next_probe)
		probe();
	if ((vpn.up && !vpn.reserve || vpn.frozen) && time() >= vpn.big_at)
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
	intercept(false, 'unlinked');
	xray_stop();
	vpn.gen++;
	stop_test();
	for (let f in [ RESULTS, SUB, SUB + '.new', NEW_SUB, NEXT_SUB, BAD_SUB, ETC + '/hosts.json',
			RUN + '/xray.json', RUN + '/sing-box.json', RUN + '/next.json', RUN + '/next.meta', RUN + '/test.log', RUN + '/prepare.json' ])
		fs.unlink(f);
	st = { update: st.update };
	save();
	block_sync();
	error = null;
	calm();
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
	log_info('subscription fetched: %s, %d bytes, next check in %d s', r.status, length(r.body ?? ''), again);
	let was = st.sub?.status, links = sprintf('%J', st.sub?.geo);
	if (r.status == 'offline' || r.status == 'bad') {
		log_warn('subscription: %s, keeping the current config', r.status);
		return schedule_config(fs.access(SUB) ? 300 : 30);
	}
	// Панель может ответить так при сбое, поэтому ждём трёх ответов подряд
	if (r.status == 'gone' && was == 'active' && ++gone < 3)
		return schedule_config(120);
	gone = 0;
	st.sub = { ...(st.sub ?? {}), status: r.status, expires_at: r.expires_at ?? st.sub?.expires_at, left: r.left, at: time(), geo: r.status == 'active' ? r.geo : st.sub?.geo };
	save();
	if (r.status != was)
		log('subscription: %s -> %s', was ?? 'none', r.status);
	if (sprintf('%J', st.sub.geo) != links)
		vpn.reselect = vpn.running;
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
		st = { ...st, url, server: st.url == url ? st.server : null, sub: { status: 'active', expires_at: r.expires_at, left: r.left, geo: r.geo } };
		save();
		error = null;
		log('router linked');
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
	log('Xray update%s: %s%s', r.version ? ' ' + r.version : '', r.result, r.reason ? ' (' + r.reason + ')' : '');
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
	if (updating || testing || loading || vpn.trial || vpn.preparing)
		return { ok: false, error: 'busy' };
	let d = UPDATE;
	run('rm', '-rf', d);
	if (!fs.mkdir(d, 0700) || run('cp', SHARE + '/update.uc', d + '/') != 0 || !write(d + '/job.json', sprintf('%J', { was_up: vpn.up && opt.enabled }))) {
		log_warn('Xray update: cannot prepare %s, no space in RAM?', d);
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
	if (vpn.up && !vpn.down && !vpn.reserve && !vpn.off)
		return 'on';
	let end = parse_time(st.sub?.expires_at);
	if (end && end <= time())
		return 'expired';
	return error in [ 'servers', 'xray', 'config', 'net' ] ? 'direct' : 'starting';
}

// Чем служба занята, пока VPN не работает или меняется сервер
function stage() {
	if (!vpn.want || error == 'no_internet' || vpn.up && !vpn.down && !vpn.reselect && !vpn.preparing || vpn.down && vpn.settled && !vpn.preparing)
		return null;
	return vpn.preparing || vpn.reselect || !vpn.running ? 'prepare' : listening() ? 'check' : 'start';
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

list_servers = () => servers(parse_sub(read(SUB)));

function choose(name) {
	let list = list_servers();
	// Первый в подписке это автовыбор
	if (name == '' || list[0]?.auto && name == list[0].name)
		name = null;
	else if (!length(filter(list, (s) => s.name == name)))
		return { ok: false, error: 'server' };
	if (name == st.server && !vpn.temp)
		return { ok: true };
	st.server = name;
	save();
	calm();
	error = null;
	vpn.crashes = 0;
	vpn.retry_at = 0;
	log('server: %s', name ?? 'auto');
	// Прежний конфиг работает, пока готовится новый
	vpn.reselect = vpn.running || vpn.preparing;
	retry_sub();
	kick();
	return { ok: true };
}

// names пуст: все серверы. '@direct' и '@vpn': напрямую и через текущий сервер
start_test = function(kind, names, done) {
	if (testing || updating || !linked() || !fs.access(SUB))
		return { ok: false, error: 'busy' };
	let list = list_servers(), known = [ ...map(filter(list, (s, i) => i || !s.auto), (s) => s.name), ...(kind == 'speed' ? [ '@direct', '@vpn' ] : []) ];
	names = length(names) ? filter(names, (n) => n in known) : filter(known, (n) => kind == 'ping');
	if (!vpn.up || !opt.enabled)
		names = filter(names, (n) => n != '@vpn');
	if (!(kind in [ 'ping', 'speed' ]) || !length(names))
		return { ok: false, error: 'server' };
	let up = uplink();
	write(RUN + '/test.json', sprintf('%J', { kind, names: slice(names, 0, 64), sub: SUB, engine: engine(), resolvers: up.dns, ipv6: up.ipv6,
		direct_url: opt.big, speed_url: opt.speed }));
	if (!net.guard(up.dns))
		return { ok: false, error: 'other' };
	let gen = vpn.gen;
	if (done) {
		// Прежний ответ не должен сойти за новый
		let old = parse(read(RESULTS) ?? '') ?? {};
		delete old[names[0]];
		write(RESULTS, sprintf('%J', old));
	}
	testing = { kind, names };
	test_process = uloop.process('/usr/bin/ucode', [ SHARE + '/test.uc' ], {}, () => {
		testing = test_process = null;
		bus.call('service', 'delete', { name: 'aproxy-roof-test' });
		for (let f in [ '/test.json', '/test-xray.json' ])
			fs.unlink(RUN + f);
		if (vpn.gen != gen)
			fs.unlink(RESULTS);
		else
			done?.();
	});
	return { ok: true };
};

// Через что пойдёт сайт
let route_id = 0, route_busy = 0;
function route(host, reply) {
	host = lc(host ?? '');
	if (!is_host(host) && !iptoarr(host))
		return reply({ ok: false, error: 'site' });
	if (!vpn.up || !vpn.meta?.routes)
		return reply({ ok: true, route: 'off' });
	if (route_busy >= 2)
		return reply({ ok: false, error: 'busy' });
	let file = `${RUN}/route-${++route_id}.json`;
	write(file, sprintf('%J', { host, ipv6: uplink().ipv6, routes: vpn.meta.routes }));
	route_busy++;
	uloop.process('/usr/bin/ucode', [ SHARE + '/route.uc', file ], {}, (rc) => {
		route_busy--;
		let r = rc == 0 ? parse(read(file) ?? '') : null;
		fs.unlink(file);
		reply(r ? { ok: true, ...r, ...(r.route == 'spare' ? { route: 'direct', via: spare_name() } : r.route == 'direct' && via.ok ? { via: opt.via } : {}) } : { ok: false, error: 'other' });
	});
}

// Версия из базы apk. При установке служба стартует раньше, чем apk её запишет, поэтому следим за изменением файла
function xray_version() {
	const DB = '/lib/apk/db/installed';
	let s = fs.stat(DB), key = `${s?.inode}-${s?.mtime}-${s?.size}`;
	if (key != xray.key)
		xray = { key, version: match(read(DB) ?? '', /(^|\n)P:xray-core\nV:([0-9]+\.[0-9]+\.[0-9]+)/)?.[2] };
	return xray.version ?? '';
}

// Устройства дома: кто сейчас в сети и кому роутер выдавал адрес
function home_devices() {
	let ips = {}, hints = bus.call('luci-rpc', 'getHostHints') ?? {}, names = {};
	for (let d in lan_devices())
		for (let l in split(output(`ip -4 neigh show dev '${d}'`) ?? '', '\n')) {
			let m = match(l, /^([0-9.]+) .*lladdr ([0-9a-f:]{17})/);
			if (m)
				ips[m[2]] ??= m[1];
		}
	for (let l in split(read('/tmp/dhcp.leases') ?? '', '\n')) {
		let m = match(l, /^[0-9]+ ([0-9a-f:]{17}) ([0-9.]+) (\S+)/);
		if (m) {
			ips[m[1]] ??= m[2];
			names[m[1]] = m[3] == '*' ? null : m[3];
		}
	}
	for (let mac, h in hints)
		if (h.name)
			names[lc(mac)] = replace(h.name, /\.[a-z]+$/, '');
	return map(uniq([ ...keys(ips), ...opt.out ]), (mac) => ({ mac, ip: ips[mac], name: names[mac] }));
}

function settings() {
	let ours = opt.networks, r = release(), all = list_servers(), hit = length(opt.exclude) ? matcher(opt.exclude) : null;
	return {
		exclude: opt.exclude, excluded: hit ? filter(map(filter(all, (s, i) => i || !s.auto), (s) => s.name), hit) : [], has_auto: !!all[0]?.auto, keep: opt.keep, on_fail: opt.on_fail,
		skip: opt.skip, skip_via: opt.skip_via, devices: home_devices(), sources: map([ opt.big, opt.speed ], (u) => split(u, '/')[2]),
		lang: uci.cursor().get('luci', 'main', 'lang'),
		engine: opt.engine, active: engine(), singbox: { installed: installed(), version: r?.version, mb: r ? int(r.size / 1048576) : null, error: core?.error, loading: !!(core?.wait || loading?.core) },
		via: opt.via, via_ok: via.ok, ports: opt.ports, dns: opt.dns, dnscrypt: !!dnscrypt(), part: part ? { loading: part.name, error: part.error, what: part.what, tunnel: part.tunnel } : null, rest: opt.rest, rules: opt.rules,
		stock: map(stock(), (l) => ({ name: split(l.name, '-')[1], error: lists[l.name]?.error,
			missing: index(l.name, '_full-') == 0 && lists[l.name]?.at ? filter(l.want, (c) => !(c in lists[l.name].codes)) : [] })),
		interfaces: map(filter(interfaces(), (i) => !(i.interface in ours) && !(i.proto in [ 'dhcpv6', 'none' ]) && i.interface != 'loopback'),
			(i) => ({ name: i.interface, proto: i.proto, up: !!i.up, ours: i.interface in TUNNELS })),
		lists: map(opt.lists, (l) => {
			let m = lists[l.name];
			return { ...l, at: m?.at, count: m?.count, codes: m?.codes ?? [], error: m?.error, missing: filter(wanted(l.name), (c) => m?.at && !(c in m.codes)),
				loading: !!loading && l.name in loading.names };
		})
	};
}

// Всё или ничего: сначала проверяем
function save_settings(a) {
	let fail = (error, what) => ({ ok: false, error, what });
	let names = [], count = 0;
	if (!(a.engine in ENGINES) || !(a.rest in REST) || type(a.rules) != 'array' || type(a.lists) != 'array' || length(a.rules) > 64 || length(a.lists) > 32)
		return fail('other');
	if (length(a.via) && (!full(a.via, /^[A-Za-z0-9_.-]{1,32}$/s) || a.via in opt.networks))
		return fail('via', a.via);
	if (!(a.dns in [ 'provider', 'dnscrypt' ]))
		return fail('other');
	let ports = a.ports ?? [];
	if (type(ports) != 'array' || length(ports) > 16 || length(filter(ports, (p) => type(p) != 'int' || p < 1 || p > 65535)))
		return fail('ports');
	let macs = (l) => uniq(map(l ?? [], (m) => lc('' + m))), skip = macs(a.skip), skip_via = filter(macs(a.skip_via), (m) => !(m in skip));
	if (length(skip) + length(skip_via) > 64 || length(filter([ ...skip, ...skip_via ], (m) => !is_mac(m))))
		return fail('other');
	let exclude = trim(a.exclude ?? '');
	if (length(exclude) > 200 || match(exclude, /[[:cntrl:]]/) || !matcher(exclude))
		return fail('exclude');
	if (!(a.on_fail in [ 'direct', 'block', opt.on_fail ]) && !(index(a.on_fail, 'via:') == 0 && length(filter(interfaces(), (i) => 'via:' + i.interface == a.on_fail && !(i.interface in opt.networks) && i.interface != 'loopback'))))
		return fail('other');
	if (a.engine == 'sing-box' && !release())
		return fail('other');
	for (let l in a.lists) {
		if (!list_name(l?.name) || l.name in names)
			return fail('list_name', l?.name);
		if (!list_url(l.url))
			return fail('list_url', l.name);
		push(names, l.name);
	}
	for (let r in a.rules) {
		if (type(r) != 'object' || !(r.action in ACTIONS) || type(r.items) != 'array' || !length(r.items) || length(r.name ?? '') > 128 || match(r.name ?? '', /[[:cntrl:]]/))
			return fail('rule', r?.name);
		if (length(r.on_fail) && !(r.on_fail in FAILS))
			return fail('other');
		if ((count += length(r.items)) > 5000)
			return fail('many');
		for (let s in r.items)
			if (type(s) != 'string' || !parse_item(s, names))
				return fail('item', '' + s);
	}
	let was = opt;
	cfg.unload('aproxy-roof');
	cfg.load('aproxy-roof');
	for (let t in [ 'rule', 'list' ]) {
		let old = [];
		cfg.foreach('aproxy-roof', t, (s) => { push(old, s['.name']); });
		for (let n in old)
			cfg.delete('aproxy-roof', n);
	}
	let put = (k, v, d) => v == d ? cfg.delete('aproxy-roof', 'main', k) : cfg.set('aproxy-roof', 'main', k, v);
	put('engine', a.engine, 'xray');
	put('rest', a.rest, 'sub');
	put('dns', a.dns, 'provider');
	put('direct_interface', length(a.via) ? a.via : null, null);
	put('direct_port', length(a.via) && length(ports) ? map(uniq(ports), (p) => '' + p) : null, null);
	put('auto_exclude', exclude, '');
	put('on_fail', a.on_fail, 'direct');
	put('keep_server', a.keep ? '1' : '0', '0');
	put('skip_device', length(skip) ? skip : null, null);
	put('direct_device', length(skip_via) ? skip_via : null, null);
	for (let l in a.lists) {
		let id = cfg.add('aproxy-roof', 'list');
		cfg.set('aproxy-roof', id, 'name', l.name);
		cfg.set('aproxy-roof', id, 'url', l.url);
	}
	for (let r in a.rules) {
		let id = cfg.add('aproxy-roof', 'rule');
		cfg.set('aproxy-roof', id, 'name', r.name ?? '');
		cfg.set('aproxy-roof', id, 'action', r.action);
		if (r.action == 'vpn' && length(r.on_fail))
			cfg.set('aproxy-roof', id, 'on_fail', r.on_fail);
		cfg.set('aproxy-roof', id, 'enabled', r.enabled === false ? '0' : '1');
		cfg.set('aproxy-roof', id, 'item', map(r.items, (s) => trim(s)));
	}
	if (!cfg.commit('aproxy-roof'))
		return fail('other');
	load_options();
	if (opt.engine != was.engine && !loading)
		core = opt.engine == 'sing-box' && installed() == null ? { wait: true } : null;
	lists_retry = 0;
	born = 0;
	vpn.no_reserve = false;
	if (opt.keep)
		vpn.temp = null;
	vpn.crashes = 0;
	vpn.retry_at = 0;
	// Если изменились только списки, новый конфиг совпадёт с рабочим и перезапуска не будет
	vpn.reselect = vpn.running || vpn.preparing;
	if (opt.dns == 'dnscrypt' && !dnscrypt())
		get_part('dnscrypt');
	load_lists(false);
	kick();
	return { ok: true };
}

// Кнопка «Обновить»: списки и sing-box, если есть новее
function update_lists(with_core) {
	if (with_core && opt.engine == 'sing-box' && installed() != release()?.version)
		core = { wait: true };
	return load_lists(!with_core) ? { ok: true } : { ok: false, error: loading || updating ? 'busy' : 'none' };
}

// Записи службы и ядра из журнала роутера, новые сверху
function journal() {
	let out = [], color = regexp('\x1b\\[[0-9;]*m', 'g');
	// Раздельно, чтобы подробный вывод ядра не вытеснил записи службы
	let tail = (names, n) => split(output(`logread -t | grep -E ' (${names})(\\[[0-9]+\\])?: ' | tail -n ${n}`) ?? '', '\n');
	for (let l in [ ...tail('aproxy-roof', 200), ...tail('xray|sing-box', 400) ]) {
		let m = match(l, /\[([0-9]+)\.([0-9]+)\] [a-z0-9]+\.([a-z]+) (aproxy-roof|xray|sing-box)(\[[0-9]+\])?: (.*)$/);
		if (!m)
			continue;
		let text = replace(m[6], color, ''), level = m[3], own = m[4] == 'aproxy-roof';
		if (!own) {
			// У ядра уровень в самой записи, время ставит и журнал роутера
			text = replace(text, /^[0-9]{4}\/[0-9]{2}\/[0-9]{2} [0-9:.]+ /, '');
			let p = match(text, /^\[?(Debug|Info|Warning|Error|DEBUG|INFO|WARN|ERROR|FATAL|PANIC)\]?(\[[0-9]+\])? */);
			level = p ? lc(p[1]) : 'info';
			text = p ? substr(text, length(p[0])) : text;
		}
		level = { notice: 'info', warn: 'warning', err: 'error', fatal: 'error', panic: 'error' }[level] ?? level;
		push(out, { n: length(out), at: +m[1] * 1000 + +substr(m[2] + '000', 0, 3), from: m[4], level, text: substr(text, 0, 600) });
	}
	sort(out, (a, b) => b.at - a.at || b.n - a.n);
	return { level: opt.log, lines: map(out, (x) => { delete x.n; return x; }) };
}

function set_log(level) {
	if (!(level in LOG_LEVELS))
		return { ok: false, error: 'other' };
	cfg.unload('aproxy-roof');
	cfg.load('aproxy-roof');
	if (level == 'warning')
		cfg.delete('aproxy-roof', 'main', 'log_level');
	else
		cfg.set('aproxy-roof', 'main', 'log_level', level);
	if (!cfg.commit('aproxy-roof'))
		return { ok: false, error: 'other' };
	load_options();
	log('log level: %s', level);
	vpn.reselect = vpn.running || vpn.preparing;
	kick();
	return { ok: true };
}

// Меняется вместе со списком серверов и результатами
function revision() {
	return join('.', map([ SUB, RESULTS ], (f) => { let s = fs.stat(f); return s ? `${s.inode}-${s.mtime}-${s.size}` : '0'; }));
}

// LuCI добавляет номер сеанса, а ubus отвергает неизвестные поля
const PAGE = { ubus_rpc_session: '' };

bus.publish('aproxy-roof', {
	status: { args: PAGE, call: (req) => req.reply({
		state: state(), enabled: opt.enabled, linked: linked(), error, blocked: !!blocked && opt.on_fail != 'direct' && (!vpn.up || vpn.reserve) && !spare, spare: vpn.up && !vpn.reserve ? null : spare,
		// stage: шаг подключения, current: сервер вместо выбранного ('' это автовыбор), rules: VPN не отвечает, но правила действуют
		// shut: при выключенном VPN сайты его правил закрыты
		shut: shut(),
		stage: stage(), current: vpn.temp ? vpn.temp.name ?? '' : null, rules: vpn.up && vpn.reserve,
		expires_at: st.sub?.expires_at, traffic_left: st.sub?.left, checked: vpn.checked,
		server: st.server, delay: vpn.up && !vpn.down && !vpn.off ? vpn.delay : null, switching: !!vpn.reselect || vpn.preparing, sub_at: st.sub?.at, testing: testing != null, revision: revision(),
		version: line(SHARE + '/version'), xray_version: xray_version(), engine: engine(), singbox_version: installed(), via: opt.via, via_ok: via.ok, loading: !!loading || !!core?.wait || !!part?.name, update: st.update, updating: !!updating
	}) },
	set_link: { args: { ...PAGE, url: '' }, call: (req) => { req.defer(); set_link(req.args.url, (r) => req.reply(r)); } },
	servers: { args: PAGE, call: (req) => req.reply({ servers: list_servers(), selected: st.server, results: parse(read(RESULTS) ?? '') ?? {}, testing }) },
	choose: { args: { ...PAGE, name: '' }, call: (req) => req.reply(choose(req.args.name ?? '')) },
	test: { args: { ...PAGE, kind: '', names: [] }, call: (req) => req.reply(start_test(req.args.kind, req.args.names ?? [])) },
	route: { args: { ...PAGE, host: '' }, call: (req) => { req.defer(); route(req.args.host, (r) => req.reply(r)); } },
	refresh: { args: PAGE, call: (req) => { fs.unlink(BAD_SUB); refresh(); req.reply({ ok: true }); } },
	settings: { args: PAGE, call: (req) => req.reply(settings()) },
	log: { args: PAGE, call: (req) => req.reply(journal()) },
	set_log: { args: { ...PAGE, level: '' }, call: (req) => req.reply(set_log(req.args.level)) },
	set_settings: { args: { ...PAGE, engine: '', via: '', ports: [], dns: 'provider', rest: '', rules: [], lists: [], skip: [], skip_via: [], exclude: '', on_fail: 'direct', keep: false }, call: (req) => req.reply(save_settings(req.args)) },
	add_tunnel: { args: { ...PAGE, conf: '' }, call: (req) => req.reply(add_tunnel(req.args.conf)) },
	del_tunnel: { args: { ...PAGE, name: '' }, call: (req) => req.reply(del_tunnel(req.args.name)) },
	update_lists: { args: { ...PAGE, core: false }, call: (req) => req.reply(update_lists(!!req.args.core)) },
	unlink: { args: PAGE, call: (req) => { forget(); req.reply({ ok: true }); } },
	set_enabled: { args: { ...PAGE, enabled: true }, call: (req) => { set_enabled(!!req.args.enabled); req.reply({ ok: true }); } },
	update: { args: PAGE, call: (req) => req.reply(start_update()) },
	// только для root
	restart_xray: { args: {}, call: (req) => {
		if (vpn.running) {
			intercept(false, 'core restart');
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
	if (d?.service == 'aproxy-roof-lists' && n.type in [ 'instance.stop', 'instance.fail' ] && loading && !lists_running())
		lists_done();
	// update.uc завершился без результата
	if (d?.service == 'aproxy-roof-update' && n.type in [ 'instance.stop', 'instance.fail' ] && updating && !update_running())
		update_done();
});
events.subscribe('service');

uloop.signal('SIGTERM', () => uloop.end());
uloop.signal('SIGHUP', () => { load_options(); vpn.retry_at = 0; vpn.crashes = 0; vpn.reselect = vpn.running; tick(); });

load_options();
load_device();
// Остатки прошлого запуска
block_sync();
net.down();
net.via(null);
xray_stop();
bus.call('service', 'delete', { name: 'aproxy-roof-lists' });
bus.call('service', 'delete', { name: 'aproxy-roof-test' });
finish_update();
updating = update_running() ? time() : null;

if (opt.engine == 'sing-box' && installed() == null)
	core = { wait: true };

let loop = uloop.interval(TICK, () => { tick(); lists_tick(); });
kick();
if (linked())
	config_timer = uloop.timer(3000, () => refresh());
log('service started, version %s, pid %s, core %s', line(SHARE + '/version'), split(fs.readlink('/proc/self') ?? '?', '/')[0], engine());
uloop.run();
net.down();
net.via(null);
xray_stop();
net.flush_dns();
