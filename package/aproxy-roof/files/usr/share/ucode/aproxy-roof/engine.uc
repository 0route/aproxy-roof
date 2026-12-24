// Ядра: Xray из репозитория OpenWrt и sing-box-extended из своих выпусков на GitHub.
'use strict';

import * as fs from 'fs';
import { RUN, XRAY, GEO, SHARE, write, parse, read, full } from 'aproxy-roof.util';
import { convert } from 'aproxy-roof.sconf';
import { load, decode } from 'aproxy-roof.geo';

export const CORE = '/usr/lib/aproxy-roof/core', SINGBOX = CORE + '/sing-box', SETS = RUN + '/sets';
export const ENGINES = [ 'xray', 'sing-box' ];

export function binary(engine) {
	return engine == 'sing-box' ? SINGBOX : XRAY;
};

// { version, url, sum } для этого процессора, пишется при сборке
export function release() {
	let all = parse(read(SHARE + '/sing-box.json') ?? '') ?? {};
	let arch = match(read('/etc/openwrt_release') ?? '', /DISTRIB_ARCH='?([a-z0-9_-]+)/)?.[1];
	return all[arch];
};

export function installed() {
	return fs.access(SINGBOX) ? trim(read(CORE + '/version') ?? '') : null;
};

// Чем реже сборка мусора, тем быстрее ядро читает большие списки: 450 тысяч доменов 3 с вместо 8. Платим памятью
let gc = (sb, mb) => sb ? '50' : mb >= 360 ? '400' : mb >= 180 ? '100' : mb > 60 ? '50' : '30';

// Часть описания службы procd
export function instance(engine, file, mb) {
	let sb = engine == 'sing-box';
	return {
		command: sb ? [ SINGBOX, 'run', '-c', file ] : [ XRAY, 'run', '-c', file ],
		env: { XRAY_LOCATION_ASSET: GEO, GOMEMLIMIT: mb + 'MiB', GOGC: gc(sb, mb) },
		user: 'aproxy-roof', group: 'aproxy-roof', no_new_privs: true, capabilities: '/etc/capabilities/aproxy-roof.json',
		mount: { [file]: '0', '/etc/ssl/certs': '0', ...(sb ? { [SETS]: '0' } : { [GEO]: '0' }) }
	};
};

// Наборы правил для sing-box: по файлу на раздел. Имя меняется вместе с исходным файлом,
// потому что sing-box сам перечитывает изменившийся набор
function collect(c) {
	let need = {}, out = [], add;
	add = (r) => {
		for (let n in r.rule_set ?? [])
			need[n] = true;
		for (let x in r.rules ?? [])
			add(x);
	};
	for (let r in [ ...c.route.rules, ...c.dns.rules ])
		add(r);
	fs.mkdir(SETS, 0750);
	fs.chown(SETS, 'root', 'aproxy-roof');
	let by = {};
	for (let n in keys(need)) {
		let m = split(n, ':');
		push(by[m[0]] ??= [], m[1]);
	}
	for (let file, codes in by) {
		let s = fs.stat(GEO + '/' + file);
		let path = (code) => `${SETS}/${file}-${code}-${s?.mtime}-${s?.size}.json`;
		let miss = filter(codes, (code) => !fs.access(path(code)));
		let data = s && length(miss) ? load(GEO + '/' + file, miss) : {};
		for (let code in codes) {
			if (code in miss && type(data[code]) != 'string')
				return null;
			if (code in miss) {
				let d = decode(data[code]);
				if (!write(path(code), sprintf('%J', { version: 3, rules: length(d) ? [ d ] : [] })))
					return null;
				fs.chown(path(code), 'root', 'aproxy-roof');
				fs.chmod(path(code), 0640);
			}
			push(out, { type: 'local', tag: `${file}:${code}`, format: 'source', path: path(code) });
		}
	}
	return out;
}

// Записать конфиг для ядра. o как у convert
export function save(engine, c, path, o) {
	if (engine == 'sing-box') {
		c = convert(c, o, (n) => { let m = match(n, /^(.*):([^:]*)$/); return `${m[1]}:${uc(m[2])}`; });
		let sets = c ? collect(c) : null;
		if (!sets)
			return false;
		if (length(sets))
			c.route.rule_set = sets;
	}
	if (!write(path, sprintf('%J', c)))
		return false;
	fs.chown(path, 'root', 'aproxy-roof');
	fs.chmod(path, 0640);
	return true;
};

// Наборы, которых нет в рабочем конфиге
export function sweep(...configs) {
	let text = join('', map(configs, (f) => read(f) ?? ''));
	for (let f in fs.lsdir(SETS) ?? [])
		if (index(text, f) < 0)
			fs.unlink(SETS + '/' + f);
};
