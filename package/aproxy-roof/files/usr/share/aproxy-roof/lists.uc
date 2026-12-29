// Загрузка списков и ядра sing-box. Группа aproxy-roof: пока VPN включён, загрузки идут через него.
// Вход:  RUN/lists.json { lists: [ { name, url, want: [разделы] } ], core: ставить sing-box }
// Выход: GEO/roof-<имя>.{site,ip}.dat, RUN/lists.out { имя: { error | count, codes, want, changed }, '@core': { error } }
'use strict';

import * as fs from 'fs';
import { RUN, GEO, read, write, parse, limited, free_space } from 'aproxy-roof.util';
import { walk, is_dat, pack, is_ip_entry, section, text_line } from 'aproxy-roof.geo';
import { file } from 'aproxy-roof.rules';
import { CORE, SINGBOX, release } from 'aproxy-roof.engine';

const MAX_TEXT = 16777216, MAX_KEEP = 25165824, MAX_CODES = 20000;
let job = parse(read(RUN + '/lists.json') ?? '') ?? {}, out = {};
// При нехватке памяти ядро закроет загрузку первой
fs.writefile('/proc/self/oom_score_adj', '900');
let quote = (s) => "'" + replace(s, /'/g, '') + "'";

// changed: файл стал другим, ядру нужен перезапуск
let changed;
function store(name, ip, data) {
	let path = `${GEO}/${file(name, ip)}`, was = fs.stat(path)?.inode;
	if (!length(data)) {
		fs.unlink(path);
		changed ||= !!was;
		return true;
	}
	if (free_space(GEO) < length(data) + 3145728 || !write(path, data))
		return false;
	changed ||= fs.stat(path)?.inode != was;
	return fs.chmod(path, 0644);
}

function list(l) {
	changed = false;
	let p = fs.popen(`wget -qO- -T 30 ${quote(l.url)} 2>/dev/null`, 'r');
	let head = p.read(65536) ?? '', pending = head, read = (n) => {
		let d = pending;
		pending = null;
		return d ?? p.read(n);
	};
	let done = (r) => { let rc = p.close(); return r.error ? r : rc != 0 ? { error: 'download' } : r; };
	if (!length(head))
		return done({ error: 'download' });
	let codes = [], keep = { '0': [], '1': [] }, size = 0, count = 0, big = false;
	if (is_dat(head)) {
		let ok = false;
		try { ok = walk(read, (code, len) => {
			push(codes, code);
			if (length(codes) > MAX_CODES)
				die('too_big');
			if (!(code in l.want))
				return false;
			size += len;
			big = big || size > MAX_KEEP;
			return !big;
		}, (code, data) => { count++; push(keep[is_ip_entry(data) ? '1' : '0'], pack(data)); }); } catch (e) { big = true; }
		if (!ok || big)
			return done({ error: big ? 'too_big' : 'bad' });
	} else {
		let rows = { domain: [], ip: [] }, tail = '', got = 0;
		for (let d = read(65536); length(d); d = read(65536)) {
			got += length(d);
			if (got > MAX_TEXT)
				return done({ error: 'too_big' });
			let lines = split(tail + d, '\n');
			tail = pop(lines);
			for (let s in lines) {
				let r = length(s) < 512 ? text_line(s) : null;
				if (r) {
					push(rows[r[0]], r[1]);
					count++;
				}
			}
		}
		let r = text_line(tail);
		if (r) {
			push(rows[r[0]], r[1]);
			count++;
		}
		// Страница ошибки вместо списка
		if (!count || match(head, /^[[:space:]]*<(!doctype|html)/i))
			return done({ error: 'bad' });
		if (length(rows.domain))
			push(keep['0'], section('ALL', rows.domain));
		if (length(rows.ip))
			push(keep['1'], section('ALL', rows.ip));
	}
	let r = done({ count, codes, want: l.want });
	if (!r.error && (!store(l.name, false, join('', keep['0'])) || !store(l.name, true, join('', keep['1']))))
		return { error: 'no_space' };
	return r.error ? r : { ...r, changed };
}

// Сразу на флеш, минуя память: файл занимает около 100 МБ
function core() {
	let r = release();
	if (!r)
		return { error: 'other' };
	fs.mkdir('/usr/lib/aproxy-roof', 0755);
	fs.mkdir(CORE, 0755);
	let tmp = SINGBOX + '.new', pipe = RUN + '/core.pipe', sum = RUN + '/core.sum';
	// UBIFS и JFFS2 сжимают файлы, остальные нет
	let packed = match(read('/proc/mounts') ?? '', / \/overlay (ubifs|jffs2) /);
	if (free_space(CORE) < (packed ? r.size : r.full) + 8388608)
		return { error: 'no_space' };
	let rc = limited(1800, [ 'sh', '-c', `set -o pipefail; rm -f ${pipe}; mkfifo ${pipe} || exit 1
		sha256sum < ${pipe} > ${sum} & wget -qO- -T 30 "$1" | tee ${pipe} | tar -xzO "$2" > ${tmp}; rc=$?; wait; rm -f ${pipe}; exit $rc`, 'sh', r.url, r.file ]);
	let ok = rc == 0 && substr(read(sum) ?? '', 0, 64) == r.sum;
	fs.unlink(sum);
	if (!ok) {
		let full = free_space(CORE) < 2097152;
		fs.unlink(tmp);
		return { error: full ? 'no_space' : 'download' };
	}
	fs.chmod(tmp, 0755);
	fs.rename(tmp, SINGBOX);
	write(CORE + '/version', r.version + '\n');
	return {};
}

if (job.core)
	out['@core'] = core();
for (let l in job.lists ?? []) {
	let r = list(l);
	// После сохранения настроек ядро перезапускается, и загрузка может оборваться
	for (let ms in [ 3000, 8000 ])
		if (r.error == 'download') {
			sleep(ms);
			r = list(l);
		}
	out[l.name] = r;
	write(RUN + '/lists.out', sprintf('%J', out));
}
write(RUN + '/lists.out', sprintf('%J', out));
