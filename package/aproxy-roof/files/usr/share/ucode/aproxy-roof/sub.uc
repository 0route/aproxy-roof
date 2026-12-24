// Загрузка подписки Remnawave. Ссылка секретная: не пишем в журнал и в ответы.
// Заголовки: https://docs.rw/features/hwid-device-limit (номер ^[a-zA-Z0-9=-]{10,64}$).
'use strict';

import { request } from 'aproxy-roof.http';
import { parse_sub, parse, full } from 'aproxy-roof.util';
import { list_url } from 'aproxy-roof.rules';
import { pick } from 'aproxy-roof.xconf';

const MAX = 1048576;

// Готовые конфиги Remnawave отдаёт по адресу <ссылка>/json
function json_url(url) {
	return match(url, /[?]|\/json\/?$/) ? null : rtrim(url, '/') + '/json';
}

export function clean_url(url) {
	url = trim(url ?? '');
	return length(url) <= 2048 && full(url, /^https:\/\/[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?\/[A-Za-z0-9._~%?=&\/+-]+$/s) ? url : null;
};

export function host(url) {
	return match(url ?? '', /^https:\/\/([A-Za-z0-9.-]+)/)?.[1];
};

// Заголовок routing: ссылки на geosite.dat и geoip.dat, под которые написаны правила подписки
//   happ://routing/onadd/<base64 от JSON>
export function geo_links(h) {
	let m = match(trim(h ?? ''), /^[a-z0-9]+:\/\/routing\/(add|onadd)\/([A-Za-z0-9+\/_=-]+)$/s), out = {};
	if (!m || length(m[2]) > 65536)
		return null;
	let s = replace(replace(replace(m[2], /=+$/, ''), /-/g, '+'), /_/g, '/');
	while (length(s) % 4)
		s += '=';
	let j = parse(b64dec(s) ?? '');
	for (let k, v in type(j) == 'object' ? j : {})
		if (lc(k) in [ 'geositeurl', 'geoipurl' ] && type(v) == 'string' && index(v, 'https://') == 0 && list_url(v))
			out[substr(lc(k), 0, -3)] = v;
	return length(out) ? out : null;
};

// cb({ status, body, expires_at, hours })
// sec: предел на всё, second: повтор по адресу /json
//   active; expired; places: нет мест; no_hwid: номер не принят;
//   gone: ссылки нет; bad: неверный ответ; offline: нет ответа
export function fetch(url, agent, dev, sec, cb, second) {
	let end = clock(true)[0] + sec;
	request({
		url, timeout: sec, max: MAX,
		headers: {
			'User-Agent': agent, 'x-hwid': dev.hwid, 'x-device-os': 'OpenWrt',
			'x-ver-os': dev.openwrt, 'x-device-model': dev.model
		}
	}, (err, r) => {
		if (err)
			return cb({ status: err == 'too_big' ? 'bad' : 'offline' });
		let h = r.headers, yes = (k) => lc(h[k] ?? '') == 'true';
		if (yes('x-hwid-max-devices-reached') || yes('x-hwid-limit'))
			return cb({ status: 'places' });
		if (yes('x-hwid-not-supported'))
			return cb({ status: 'no_hwid' });
		if (second && r.status >= 400 && r.status < 500 && r.status != 429)
			return cb({ status: 'bad' });
		if (r.status in [ 403, 404, 410 ])
			return cb({ status: 'gone' });
		if (r.status != 200)
			return cb({ status: r.status >= 500 || r.status == 429 ? 'offline' : 'bad' });
		let e = +(match(h['subscription-userinfo'] ?? '', /expire=([0-9]+)/)?.[1] ?? 0);
		let t = e ? gmtime(e) : null;
		let out = {
			body: r.body, left: null, geo: geo_links(h.routing), hours: +(match(h['profile-update-interval'] ?? '', /^[0-9]+/)?.[0] ?? 0),
			expires_at: t ? sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ', t.year, t.mon, t.mday, t.hour, t.min, t.sec) : null
		};
		// total=0: без ограничения
		let u = {};
		for (let m in match(h['subscription-userinfo'] ?? '', /(upload|download|total)=([0-9]+)/g) ?? [])
			u[m[1]] = +m[2];
		if (u.total)
			out.left = max(0, u.total - (u.upload ?? 0) - (u.download ?? 0));
		// В просроченной подписке серверы ненастоящие
		if (e && e <= time())
			return cb({ ...out, status: 'expired', body: null });
		if (pick(parse_sub(r.body)))
			return cb({ ...out, status: 'active' });
		let next = second ? null : json_url(url);
		next ? fetch(next, agent, dev, max(1, end - clock(true)[0]), cb, true) : cb({ ...out, status: 'bad' });
	});
};
