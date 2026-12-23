// Файлы, запуск программ, журнал.
'use strict';

import * as fs from 'fs';
import { rand } from 'math';

export const ETC = '/etc/aproxy-roof';          // сохраняется при обновлении прошивки
export const RUN = '/var/run/aproxy-roof';      // в памяти
export const SHARE = '/usr/share/aproxy-roof';
export const XRAY = '/usr/bin/xray';
export const GEO = '/usr/share/aproxy-roof/geo';

// В журнал не пишем ссылки, ключи, адреса и сайты.
export function log(fmt, ...args) {
	warn(sprintf(fmt, ...args) + '\n');
};

export function read(path) {
	return fs.readfile(path);
};

export function line(path) {
	return trim(fs.readfile(path) ?? '') || null;
};

// Запись через временный файл. Без изменений флеш не трогаем.
export function write(path, data) {
	if (fs.readfile(path) === data)
		return true;
	let tmp = path + '.new';
	fs.unlink(tmp);
	let f = fs.open(tmp, 'w', 0600);
	if (!f)
		return false;
	let ok = f.write(data) === length(data);
	ok = f.flush() !== null && ok;
	f.close();
	if (!ok || !fs.rename(tmp, path)) {
		fs.unlink(tmp);
		return false;
	}
	return true;
};

export function parse(text) {
	try { return json(text); } catch (e) { return null; }
};

// Предел числа значений: 1 МБ из скобок и запятых занял бы сотни мегабайт памяти.
export function parse_sub(text) {
	return type(text) == 'string' && length(replace(text, /[^\[{,]+/gs, '')) <= 60000 ? parse(text) : null;
};

// Совпадение всей строки. Нужен флаг s: без него ^ и $ в ucode срабатывают на каждой строке,
// и «имя\nкоманда» проходит проверку. Нулевой байт обрывает строку, проверяется отдельно.
export function full(s, re) {
	return type(s) == 'string' && index(s, '\0') < 0 && !!match(s, re);
};

// Имя хоста, безопасное для командной строки
export function is_host(s) {
	return full(s, /^[A-Za-z0-9_][A-Za-z0-9._-]*$/s) && length(s) <= 253;
};

export function run(...argv) {
	return system(argv);
};

export function output(cmd) {
	let p = fs.popen(cmd, 'r');
	if (!p)
		return null;
	let out = p.read('all');
	return p.close() === 0 ? out : null;
};

// RFC 3339 UTC -> секунды
export function parse_time(s) {
	let m = match(s ?? '', /^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})/);
	return m ? timegm({ year: +m[1], mon: +m[2], mday: +m[3], hour: +m[4], min: +m[5], sec: +m[6] }) : null;
};

export function jitter(sec) {
	return int(sec * (80 + rand() % 41) / 100);
};
