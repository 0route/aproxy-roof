// Обновление Xray из репозитория OpenWrt. Работает из копии в /var/run.
// Если новая версия не прошла проверку или не дала связи, возвращаются прежние файлы.
// Вход: job.json { was_up }.
'use strict';

import * as fs from 'fs';
import * as ubus from 'ubus';

const DIR = '/var/run/aproxy-roof-update', PREV = '/usr/lib/aproxy-roof/prev', RESULT = '/etc/aproxy-roof/update.json';
const SHARE = '/usr/share/aproxy-roof', GEO = SHARE + '/geo', XRAY = '/usr/bin/xray', CONFIG = '/var/run/aproxy-roof/xray.json';
const DOWNLOAD = '900', CHECK = '150';   // с, на одну загрузку и на проверку конфига
const NAME = 'xray-core';

let job = {}, file;
try { job = json(fs.readfile(DIR + '/job.json')); } catch (e) {}

function sh(script, ...args) {
	return system([ 'sh', '-c', script, 'sh', ...args ]);
}
function out(cmd) {
	let p = fs.popen(cmd, 'r'), t = p.read('all');
	return p.close() === 0 ? t : '';
}
// С пределом времени. script должен заканчиваться на exec, иначе остановится только оболочка
function fetching(script, ...args) {
	return system([ SHARE + '/limit.sh', DOWNLOAD, 'sh', '-c', script, 'sh', ...args ]);
}
// keep: оставить копию, вернулись не все файлы
function finish(result, reason, keep) {
	let f = fs.open(RESULT + '.new', 'w', 0600);
	if (f) {
		f.write(sprintf('%J', { version: job.version, result, reason }));
		f.close();
		fs.rename(RESULT + '.new', RESULT);
	}
	// Порядок важен на случай отключения питания
	if (!keep)
		sh('sync; rm -f "$1/.job"; sync; rm -rf "$1"', PREV);
	// Если служба ещё запускается, она прочитает файл сама
	ubus.connect()?.call('aproxy-roof', 'update_done');
	sh('rm -rf "$1"; ubus call service delete \'{"name":"aproxy-roof-update"}\'', DIR);
	exit(0);
}
let ver = (s) => map(slice(match(s ?? '', /^([0-9]+)\.([0-9]+)\.([0-9]+)/) ?? [], 1), (x) => +x);
function compare(a, b) {
	let x = ver(a), y = ver(b);
	for (let i = 0; i < 3; i++)
		if (x[i] != y[i]) return x[i] > y[i] ? 1 : -1;
	return 0;
}

// Прошлый возврат не завершился
if (fs.access(PREV + '/.job'))
	sh('"$1" -q', SHARE + '/recover.sh');

// Часть репозиториев могла не ответить
let updated = fetching('exec apk update >"$1/apk.log" 2>&1', DIR) == 0;
let query = (where) => { try { return json(out(`apk query ${where} --format json --fields name,version,file-size ${NAME}`)); } catch (e) {} };
let own = query('--installed')?.[0]?.version, found;
for (let x in query('--available') ?? [])
	if (x?.name == NAME && compare(x.version, found?.version ?? own) > 0)
		found = x;
if (!found) {
	warn('Xray update: no new version\n');
	updated ? finish('none') : finish('failed', 'download');
}
job.version = match(found.version, /^[0-9]+\.[0-9]+\.[0-9]+/)[0];
warn('Xray update: installing ', job.version, '\n');

let free_kb = (path) => +(match(out(`df -Pk ${path}`), /\n\S+ +\d+ +\d+ +(\d+)/)?.[1] ?? 0);
let size = found['file-size'];
if (type(size) != 'int' || size > 67108864)
	finish('failed', 'other');
if (free_kb('/usr/bin') < size / 1024 * 1.4 + 3072 || free_kb('/tmp') < size / 1024 + 8192)
	finish('failed', 'no_space');

if (fetching('cd "$1" && exec apk fetch -o "$1" "$2" >"$1/apk.log" 2>&1', DIR, NAME) != 0)
	finish('failed', match(fs.readfile(DIR + '/apk.log') ?? '', /invalid|signature|UNTRUSTED/i) ? 'signature' : 'download');
file = fs.glob(`${DIR}/${NAME}-[0-9]*.apk`)[0];
if (!file || system([ 'apk', 'verify', '-q', file ]) != 0)
	finish('failed', 'signature');
let info = out(`apk adbdump ${file} | head -n 20`);
if (match(info, /\n  name: (\S+)/)?.[1] != NAME || compare(match(info, /\n  version: (\S+)/)?.[1], job.version) != 0)
	finish('failed', 'signature');

// Жёсткие ссылки: место не нужно, apk заменяет файлы переименованием

let files = filter(split(out(`apk info -qL ${NAME}`), '\n'), (f) => match(f, /^(usr|lib|www|etc)\//));
sh('rm -rf "$1"; mkdir -p "$1"', PREV);
if (!length(files))
	finish('failed', 'install');
// База apk тоже, иначе после возврата останется новый номер версии
for (let f in [ ...files, 'etc/apk/world', ...map(filter(fs.glob('/lib/apk/db/*'), (f) => !match(f, /lock$/)), (f) => substr(f, 1)) ])
	if (sh('mkdir -p "$1/$(dirname "$2")" && { ln "/$2" "$1/$2" 2>/dev/null || cp -p "/$2" "$1/$2"; }', PREV, f) != 0)
		finish('failed', 'no_space');
fs.writefile(PREV + '/.job', sprintf('%J', job));

let bus = ubus.connect();
let status = () => ubus.connect()?.call('aproxy-roof', 'status');

function wait_up(sec) {
	let end = clock(true)[0] + 1800;
	for (let i = 0; i < sec; i += 2) {
		let s = status();
		// VPN выключен или подписка кончилась, проверять нечего
		if (s?.state in [ 'off', 'unlinked', 'expired', 'places', 'no_hwid', 'gone' ])
			return true;
		// Нет интернета: срок не идёт, но не дольше получаса
		if (s?.state == 'no_internet' && clock(true)[0] < end) {
			i = 0;
			sleep(5000);
			continue;
		}
		if (s?.state == 'on' && (s.checked || !job.was_up))
			return true;
		// VPN не работал и до обновления: достаточно, что Xray запустился
		if (s && !job.was_up && i >= 60 && s.state != 'starting' && s.error != 'xray')
			return true;
		sleep(2000);
	}
	return false;
}

let restart = () => bus.call('aproxy-roof', 'restart_xray');

function roll_back(reason) {
	warn('Xray update: rolling back: ', reason, '\n');
	let ok = sh('exec "$1" -q', DIR + '/recover.sh') == 0;
	restart();
	wait_up(60);
	finish('rolled_back', reason, !ok);
}

// Возврат делает прежний recover.sh
sh('cp "$1/recover.sh" "$2/" && chmod 700 "$2/recover.sh"', SHARE, DIR);
let rc = sh('apk add --no-network --force-missing-repositories --no-interactive "$1" >"$2/apk.log" 2>&1', file, DIR);
// Может понадобиться новая зависимость
if (rc != 0) {
	fetching('exec apk update >/dev/null 2>&1');
	rc = fetching('exec apk add --no-interactive "$1" >"$2/apk.log" 2>&1', file, DIR);
}
fs.unlink(file);
// apk закрепил пакет за файлом, возвращаем прежний список
sh('cp "$1/etc/apk/world" /etc/apk/world.new && mv /etc/apk/world.new /etc/apk/world', PREV);
if (rc != 0) {
	warn(fs.readfile(DIR + '/apk.log') ?? '');
	// Файлы не изменились, возвращать нечего
	if (!length(filter(files, (f) => sh('[ "$1/$2" -ef "/$2" ] || cmp -s "$1/$2" "/$2"', PREV, f) != 0)))
		finish('failed', 'install');
	roll_back('install');
}

// Проверка до перезапуска, прежний Xray ещё работает
if (fs.access(CONFIG) && system([ SHARE + '/limit.sh', CHECK, SHARE + '/core-test.sh', XRAY, GEO, CONFIG ]) != 0)
	roll_back('config_test');
if (sh('"$1" version >/dev/null 2>&1', XRAY) != 0)
	roll_back('config_test');
restart();
sleep(1000);

if (!wait_up(150))
	roll_back(status() ? 'no_connection' : 'start');
finish('installed');
