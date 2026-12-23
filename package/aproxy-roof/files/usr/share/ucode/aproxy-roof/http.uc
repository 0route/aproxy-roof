// HTTP поверх uclient, без блокировки цикла.
'use strict';

import * as uclient from 'uclient';
import * as uloop from 'uloop';

const CA = '/etc/ssl/certs/ca-certificates.crt';

// Сработавший таймер ucode не освобождает память, пока не вызван cancel().
export function later(ms, fn) {
	let t;
	t = uloop.timer(ms, () => { t.cancel(); fn(); });
	return t;
};

// o: { method, url, headers, body, timeout (с), max (байт), proxy, enough, seconds }
// proxy: адрес для соединения, только http://. enough: сколько байт достаточно, тело не хранится
// seconds: предел загрузки с первого байта
// cb(ошибка | null, { status, headers, body, got, ms: весь запрос, data_ms: загрузка })
export function request(o, cb) {
	let c, parts = [], got = 0, done = false, timer, first, limit;
	let now = () => { let t = clock(true); return t[0] * 1000 + int(t[1] / 1000000); };
	let start = now();

	function finish(err, res) {
		if (done)
			return;
		done = true;
		timer?.cancel();
		limit?.cancel();
		if (res)
			res = { ...res, got, ms: now() - start, data_ms: first ? now() - first : 0 };
		// нельзя освобождать соединение в его обработчике
		later(0, () => { c?.free(); c = null; cb(err, res); });
	}

	c = uclient.new(o.proxy ?? o.url, null, {
		data_read: () => {
			let d;
			while (!done && (d = c.read()) != null && length(d)) {
				got += length(d);
				if (!first) {
					first = now();
					if (o.seconds)
						limit = uloop.timer(o.seconds * 1000, () => finish(null, { status: c.status().status, headers: {}, body: '' }));
				}
				if (o.enough) {
					if (got >= o.enough)
						return finish(null, { status: c.status().status, headers: {}, body: '' });
					continue;
				}
				push(parts, d);   // склейка в конце, так быстрее
				if (got > (o.max ?? 1048576))
					return finish('too_big');
			}
		},
		data_eof: () => {
			let s = c.status(), headers = {};
			for (let k, v in c.get_headers() ?? {})
				headers[lc(k)] = v;
			finish(null, { status: s.status, headers, body: join('', parts) });
		},
		error: (code) => finish('net_' + code)
	});
	if (!c)
		return later(0, () => cb('bad_url'));

	timer = uloop.timer((o.timeout ?? 20) * 1000, () => finish('timeout'));
	// uclient: соединение с адресом из new, сюда передаётся URL запроса
	if (o.proxy && !c.set_proxy_url(o.url))
		return finish('bad_url');
	if (match(o.proxy ?? o.url, /^https:/) && !c.ssl_init({ ca_files: [ CA ], verify: true }))
		return finish('tls_init');
	c.set_timeout((o.timeout ?? 20) * 1000);

	let arg = { headers: o.headers ?? {} };
	if (o.body != null)
		arg.post_data = o.body;
	if (!c.connect() || !c.request(o.method ?? 'GET', arg))
		finish('connect');
};
