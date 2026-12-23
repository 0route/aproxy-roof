'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const call = {
	status: rpc.declare({ object: 'aproxy-roof', method: 'status' }),
	setLink: rpc.declare({ object: 'aproxy-roof', method: 'set_link', params: [ 'url' ] }),
	unlink: rpc.declare({ object: 'aproxy-roof', method: 'unlink' }),
	servers: rpc.declare({ object: 'aproxy-roof', method: 'servers' }),
	choose: rpc.declare({ object: 'aproxy-roof', method: 'choose', params: [ 'name' ] }),
	test: rpc.declare({ object: 'aproxy-roof', method: 'test', params: [ 'kind', 'names' ] }),
	refresh: rpc.declare({ object: 'aproxy-roof', method: 'refresh' }),
	update: rpc.declare({ object: 'aproxy-roof', method: 'update' }),
	enable: rpc.declare({ object: 'aproxy-roof', method: 'set_enabled', params: [ 'enabled' ] })
};

const TEXT = {
	ru: {
		subtitle: 'VPN для всех устройств дома',
		unlinked: [ 'Роутер не подключён', 'Вставьте ссылку на подписку, и VPN заработает для всех устройств дома.' ],
		starting: [ 'Подключаемся', 'Интернет пока работает напрямую.' ],
		on: [ 'Работает', 'Устройства дома подключены через VPN.' ],
		direct: [ 'Нет связи с серверами VPN', 'Интернет работает напрямую. Роутер сам подключится, когда связь появится.' ],
		no_internet: [ 'Нет интернета от провайдера', 'Проверьте кабель и оплату интернета. VPN подключится сам, когда интернет появится.' ],
		off: [ 'Выключено', 'Интернет работает напрямую.' ],
		expired: [ 'Подписка закончилась', 'Интернет работает напрямую. Продлите подписку, и роутер подключится сам.' ],
		places: [ 'Все места заняты', 'Интернет работает напрямую. Освободите место в подписке, и роутер подключится сам.' ],
		no_hwid: [ 'Подписка не приняла роутер', 'Интернет работает напрямую. Напишите в поддержку вашего VPN.' ],
		gone: [ 'Ссылка больше не работает', 'Интернет работает напрямую. Скопируйте новую ссылку и вставьте её сюда.' ],
		stopped: [ 'Aproxy Roof не запущен', 'Интернет работает напрямую. Перезагрузите роутер.' ],
		on_manual: 'Устройства дома подключены через выбранный сервер.', direct_manual: 'Выбранный сервер не отвечает, интернет работает напрямую. Включите автовыбор или возьмите другой сервер.',
		server: 'Сервер', delay: 'Отклик', sub: 'Подписка', traffic: 'Осталось', ms: '%d мс', gb: '%s ГБ', till: 'до %s', auto: 'Автовыбор',
		auto_hint: 'Роутер сам берёт сервер, который отвечает лучше других.', servers: 'Серверы', ping: 'Проверить отклик', pinging: 'Проверяем', no_answer: 'нет ответа', not_tested: 'не проверен',
		other: 'Другие', plain: 'Обычный', chosen: 'Выбран', connecting: 'Подключаемся', speed: 'Скорость', speed_run: 'Измерить', speed_again: 'Ещё раз', speed_wait: 'Качаем', speed_bad: 'не скачалось', mbit: '%s Мбит/с',
		checks: 'Проверка', speed_title: 'Скорость интернета', speed_hint: 'Скачиваем файл около 10 секунд: напрямую с Яндекса, через VPN с Cloudflare.', direct_row: 'Напрямую', vpn_row: 'Через VPN', sites_title: 'Сайты',
		change: 'Сменить ссылку', reload: 'Обновить подписку', updated: 'Обновлена %s', busy: 'Уже идёт другая проверка. Дождитесь её конца.', failed: 'Не получилось. Попробуйте ещё раз.', switch_label: 'VPN для дома',
		check: 'Проверить сайты', check_hint: 'Проверка идёт с устройства, на котором открыта эта страница.', site_ok: 'открывается', site_bad: 'не открывается', site_wait: 'проверяем',
		link_label: 'Ссылка на подписку', link_hint: 'Та же, что в приложении на телефоне. Начинается с https://', connect: 'Подключить',
		turn_on: 'Включить', turn_off: 'Выключить', unlink: 'Отвязать', cancel: 'Отмена',
		unlink_q: 'Отвязать роутер?', unlink_t: 'Устройства дома перестанут работать через VPN. Чтобы подключить роутер снова, понадобится ссылка.',
		unlink_place: 'Место в подписке освободится, когда вы удалите роутер из списка устройств там, где оформляли подписку.',
		update: 'Обновить Xray', updating: 'Обновляем. Это займёт несколько минут, VPN ненадолго прервётся.', news: 'Новые версии Aproxy Roof на GitHub',
		up: { none: 'Стоит последняя версия Xray.', installed: 'Xray обновлён.', rolled_back: 'Новый Xray не заработал, вернули прежний.',
			no_space: 'На роутере мало места для нового Xray.', download: 'Не удалось скачать. Проверьте интернет и попробуйте ещё раз.', other: 'Обновить не получилось, работает прежняя версия.' },
		errors: {
			link: 'Это не похоже на ссылку подписки. Скопируйте её целиком, она начинается с https://',
			offline: 'Сервер подписки не отвечает. Проверьте интернет и попробуйте ещё раз.',
			bad: 'По этой ссылке нет настроек для роутера. Проверьте, что скопировали ссылку на подписку, а не на один сервер.',
			gone: 'Такой подписки нет. Возможно, ссылку сменили: скопируйте новую.',
			expired: 'Подписка закончилась. Продлите её и вставьте ссылку ещё раз.',
			places: 'Все места заняты. Освободите место в подписке и попробуйте ещё раз.',
			no_hwid: 'Подписка не приняла роутер. Напишите в поддержку вашего VPN.',
			other: 'Не получилось подключиться. Попробуйте ещё раз.'
		}
	},
	en: {
		subtitle: 'VPN for every device at home',
		unlinked: [ 'Router is not connected', 'Paste your subscription link and the VPN will work for every device at home.' ],
		starting: [ 'Connecting', 'The internet works directly for now.' ],
		on: [ 'On', 'Your home devices are connected through the VPN.' ],
		direct: [ 'Can’t reach the VPN servers', 'The internet works directly. The router will reconnect by itself.' ],
		no_internet: [ 'No internet from the provider', 'Check the cable and the provider’s bill. The VPN will connect by itself when the internet is back.' ],
		off: [ 'Off', 'The internet works directly.' ],
		expired: [ 'Subscription ended', 'The internet works directly. Renew the subscription and the router will reconnect by itself.' ],
		places: [ 'All device slots are taken', 'The internet works directly. Free up a slot in your subscription and the router will reconnect by itself.' ],
		no_hwid: [ 'The subscription did not accept the router', 'The internet works directly. Contact your VPN support.' ],
		gone: [ 'The link no longer works', 'The internet works directly. Copy the new link and paste it here.' ],
		stopped: [ 'Aproxy Roof is not running', 'The internet works directly. Restart the router.' ],
		on_manual: 'Your home devices are connected through the server you chose.', direct_manual: 'The chosen server does not answer, the internet works directly. Turn on automatic choice or pick another server.',
		server: 'Server', delay: 'Response', sub: 'Subscription', traffic: 'Left', ms: '%d ms', gb: '%s GB', till: 'until %s', auto: 'Automatic',
		auto_hint: 'The router picks the server that answers best.', servers: 'Servers', ping: 'Check response', pinging: 'Checking', no_answer: 'no answer', not_tested: 'not checked',
		other: 'Other', plain: 'Standard', chosen: 'Chosen', connecting: 'Connecting', speed: 'Speed', speed_run: 'Measure', speed_again: 'Again', speed_wait: 'Downloading', speed_bad: 'download failed', mbit: '%s Mbit/s',
		checks: 'Checks', speed_title: 'Internet speed', speed_hint: 'Downloads a file for about 10 seconds: directly from Yandex, through the VPN from Cloudflare.', direct_row: 'Direct', vpn_row: 'Through VPN', sites_title: 'Websites',
		change: 'Change the link', reload: 'Update subscription', updated: 'Updated %s', busy: 'Another check is running. Wait until it ends.', failed: 'That did not work. Please try again.', switch_label: 'VPN at home',
		check: 'Check websites', check_hint: 'The check runs from the device showing this page.', site_ok: 'opens', site_bad: 'does not open', site_wait: 'checking',
		link_label: 'Subscription link', link_hint: 'The same one you use in the phone app. It starts with https://', connect: 'Connect',
		turn_on: 'Turn on', turn_off: 'Turn off', unlink: 'Unlink', cancel: 'Cancel',
		unlink_q: 'Unlink the router?', unlink_t: 'Home devices will stop using the VPN. You will need the link to connect the router again.',
		unlink_place: 'The device slot becomes free after you remove the router from the device list where you got the subscription.',
		update: 'Update Xray', updating: 'Updating. This takes a few minutes, the VPN will pause briefly.', news: 'New Aproxy Roof versions on GitHub',
		up: { none: 'Xray is up to date.', installed: 'Xray has been updated.', rolled_back: 'The new Xray did not work, the previous one is back.',
			no_space: 'Not enough space on the router for the new Xray.', download: 'Download failed. Check the internet connection and try again.', other: 'The update failed, the previous version is still in use.' },
		errors: {
			link: 'This does not look like a subscription link. Copy all of it, it starts with https://',
			offline: 'The subscription server is not responding. Check the internet connection and try again.',
			bad: 'There are no router settings at this link. Make sure you copied the subscription link, not a link to a single server.',
			gone: 'There is no such subscription. The link may have been changed: copy the new one.',
			expired: 'The subscription has ended. Renew it and paste the link again.',
			places: 'All device slots are taken. Free up a slot in your subscription, then try again.',
			no_hwid: 'The subscription did not accept the router. Contact your VPN support.',
			other: 'Could not connect. Please try again.'
		}
	}
};

// Подписка действует
const LIVE = [ 'on', 'off', 'starting', 'direct', 'no_internet' ];

const SITES = [
	[ 'YouTube', 'https://www.youtube.com/favicon.ico' ], [ 'Telegram', 'https://web.telegram.org/favicon.ico' ],
	[ 'ChatGPT', 'https://chatgpt.com/favicon.ico' ], [ 'GitHub', 'https://github.com/favicon.ico' ],
	[ 'Яндекс', 'https://ya.ru/favicon.ico', 'Yandex' ], [ 'Госуслуги', 'https://www.gosuslugi.ru/favicon.ico', 'Gosuslugi' ]
];

// Язык LuCI, иначе браузера
const lang = /^ru/i.test(L.env.lang && L.env.lang != 'auto' && L.env.lang != 'en' ? L.env.lang : navigator.language) ? 'ru' : 'en';
const T = TEXT[lang];

const LINKED = [ ...LIVE, 'expired', 'places', 'no_hwid', 'gone' ];

const CSS = `
.roof { --v:#6a2cff; --v-text:#5b21e6; --ok:#137544; --warn:#905a0a; --err:#b7393d; --line:color-mix(in srgb,currentColor 16%,transparent);
	--fill:color-mix(in srgb,currentColor 5%,transparent); --dim:color-mix(in srgb,currentColor 68%,transparent); max-width:1080px; font-size:14px; line-height:20px; }
.roof.dark { --v:#7b44ff; --v-text:#b79bff; --ok:#34c77b; --warn:#e0a23c; --err:#f0606a; }
.roof *, .roof *::before, .roof *::after { box-sizing:border-box; }
.roof h3, .roof h4, .roof p, .roof dl, .roof dd, .roof ul { margin:0; padding:0; border:0; background:none; }
.roof h3 { font-size:20px; line-height:26px; font-weight:600; }
.roof h4 { font-size:15px; line-height:22px; font-weight:600; }
.roof section { margin-top:36px; }
.roof .dim { color:var(--dim); }
.roof .num { font-variant-numeric:tabular-nums; }

.roof button { font:inherit; color:inherit; cursor:pointer; margin:0; }
.roof .btn2 { min-height:36px; padding:7px 14px; border:1px solid var(--line); border-radius:10px; background:none; font-weight:600; white-space:nowrap; box-shadow:none; text-shadow:none; }
.roof .btn2:hover:not(:disabled) { border-color:var(--v); }
.roof .btn2.main { background:var(--v); border-color:var(--v); color:#fff; }
.roof .btn2.bad { color:var(--err); }
.roof button:disabled { opacity:.6; cursor:default; }
.roof button:focus-visible, .roof input:focus-visible { outline:2px solid var(--v-text); outline-offset:2px; }

.roof .hero { margin-top:16px; padding:24px; border-radius:20px; background:var(--fill); }
.roof .hero.on { background:color-mix(in srgb,var(--v) 13%,transparent); }
.roof .hero.warn { background:color-mix(in srgb,var(--warn) 15%,transparent); }
.roof .top { display:flex; justify-content:space-between; align-items:flex-start; gap:20px; }
.roof .word { font-size:32px; line-height:38px; font-weight:700; letter-spacing:-.01em; }
.roof .top p { margin-top:6px; max-width:62ch; font-size:15px; line-height:22px; }
.roof .switch { flex:none; position:relative; width:76px; height:44px; border:0; border-radius:22px; padding:0; background:color-mix(in srgb,currentColor 28%,transparent); transition:background .15s; }
.roof .switch::after { content:''; position:absolute; top:5px; left:5px; width:34px; height:34px; border-radius:50%; background:#fff; transition:transform .15s; }
.roof .switch[aria-checked=true] { background:var(--v); }
.roof .switch[aria-checked=true]::after { transform:translateX(32px); }
.roof .facts { display:flex; flex-wrap:wrap; gap:14px 40px; margin-top:22px; }
.roof .facts dt { color:var(--dim); font-weight:400; font-size:13px; line-height:18px; }
.roof .facts dd { font-size:16px; line-height:22px; font-weight:600; }

.roof .head { display:flex; flex-wrap:wrap; justify-content:space-between; align-items:center; gap:10px 16px; margin-bottom:14px; }
.roof .land { display:grid; grid-template-columns:148px 1fr; gap:10px 16px; padding:14px 0; }
.roof .land > h4 { display:flex; align-items:center; gap:10px; align-self:start; min-height:44px; }
.roof .iso { flex:none; display:grid; place-items:center; width:38px; height:26px; border:2px solid currentColor; border-radius:13px; font-size:13px; font-weight:700; }
.roof .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(190px,1fr)); gap:10px; }
.roof .srv { position:relative; display:flex; flex-direction:column; padding:12px 14px 10px; border-radius:14px; background:var(--fill); box-shadow:inset 0 0 0 1px transparent; transition:box-shadow .1s; }
.roof .srv:hover { box-shadow:inset 0 0 0 1px var(--v); }
.roof .srv.sel { background:color-mix(in srgb,var(--v) 14%,transparent); box-shadow:inset 0 0 0 2px var(--v); }
.roof .pick { border:0; background:none; padding:0; text-align:left; font-weight:600; font-size:15px; line-height:20px; overflow-wrap:anywhere; }
.roof .pick::after { content:''; position:absolute; inset:0; border-radius:14px; }
.roof .pick:focus-visible { outline:0; } .roof .pick:focus-visible::after { outline:2px solid var(--v-text); outline-offset:2px; }
.roof .kind { display:flex; flex-wrap:wrap; align-items:center; gap:4px 8px; margin-top:6px; font-size:12px; line-height:16px; }
.roof .badge { padding:2px 8px; border-radius:6px; background:color-mix(in srgb,currentColor 10%,transparent); }
.roof .badge.hy { background:color-mix(in srgb,#d6409f 20%,transparent); } .roof .badge.xh { background:color-mix(in srgb,#2f8fe8 20%,transparent); } .roof .badge.re { background:color-mix(in srgb,#2fa36b 22%,transparent); }
.roof .kind b { color:var(--v-text); font-weight:600; font-size:13px; }
.roof .sig { display:flex; align-items:center; gap:8px; margin-top:10px; font-weight:600; }
.roof .bars { flex:none; display:flex; align-items:flex-end; gap:2px; height:14px; }
.roof .bars i { width:4px; border-radius:1px; background:color-mix(in srgb,currentColor 22%,transparent); }
.roof .bars i:nth-child(1) { height:5px; } .roof .bars i:nth-child(2) { height:8px; } .roof .bars i:nth-child(3) { height:11px; } .roof .bars i:nth-child(4) { height:14px; }
.roof .bars.ok i.f { background:var(--ok); } .roof .bars.warn i.f { background:var(--warn); } .roof .bars.err i.f { background:var(--err); }
.roof .spd { display:flex; flex-wrap:wrap; justify-content:space-between; align-items:center; gap:0 8px; margin-top:6px; font-size:13px; white-space:nowrap; }
.roof .spd button { position:relative; z-index:1; border:0; background:none; margin:-4px -8px -4px 0; padding:8px; min-height:36px; color:var(--v-text); font-weight:600; border-radius:8px; }
.roof .spd button:hover:not(:disabled) { text-decoration:underline; }
.roof .auto { flex-direction:row; align-items:center; justify-content:space-between; gap:16px; padding:16px; margin-bottom:6px; }
.roof .auto .pick { font-size:16px; line-height:22px; }

.roof .cols { display:grid; grid-template-columns:1fr 1fr; gap:32px 40px; }
.roof .cols .head { min-height:36px; margin-bottom:10px; }
.roof .meter { display:grid; grid-template-columns:96px 1fr 104px; align-items:center; gap:12px; min-height:34px; }
.roof .meter .track { height:10px; border-radius:5px; background:var(--fill); overflow:hidden; }
.roof .meter .track i { display:block; height:100%; border-radius:5px; background:color-mix(in srgb,currentColor 45%,transparent); transition:width .25s; }
.roof .meter.vpn .track i { background:var(--v); }
.roof .meter .num { text-align:right; font-weight:600; white-space:nowrap; }
.roof .sites { list-style:none; display:grid; grid-template-columns:1fr 1fr; gap:4px 20px; }
.roof .sites li { list-style:none; margin:0; display:flex; justify-content:space-between; gap:10px; min-height:30px; align-items:center; line-height:20px; color:inherit; }
.roof .sites .ok { color:var(--ok); } .roof .sites .err { color:var(--err); }
.roof .hint { margin-top:10px; font-size:13px; line-height:18px; color:var(--dim); max-width:62ch; }

.roof .row { display:flex; flex-wrap:wrap; gap:10px; }
.roof .link { max-width:640px; }
.roof .link label { display:block; font-weight:600; margin-bottom:8px; }
.roof .link input { flex:1 1 260px; width:auto; min-width:0; height:44px; margin:0; padding:0 14px; border:1px solid color-mix(in srgb,currentColor 45%,transparent); border-radius:10px; background:transparent; color:inherit; font-size:16px; box-shadow:none; }
.roof .link .btn2 { min-height:44px; padding:0 22px; }
.roof .error { margin-top:12px; padding:10px 14px; border-radius:10px; background:color-mix(in srgb,var(--err) 14%,transparent); }
.roof .foot { margin-top:36px; display:flex; flex-wrap:wrap; align-items:center; gap:10px 16px; font-size:13px; }
.roof .foot span { color:var(--dim); }
@media (max-width:760px) {
	.roof .hero { padding:20px 16px; border-radius:16px; } .roof .word { font-size:26px; line-height:32px; }
	.roof .land { grid-template-columns:1fr; } .roof .land > h4 { min-height:0; } .roof .cols { grid-template-columns:1fr; }
	.roof .grid { grid-template-columns:1fr 1fr; } .roof .facts { gap:14px 28px; }
}
@media (max-width:400px) { .roof .sites { grid-template-columns:1fr; } }
@media (prefers-reduced-motion:reduce) { .roof * { transition:none !important; } }
`;

const flat = (list) => list.flat(2).filter((c) => c != null && c !== '' && c !== false);

// Дети всегда списком: одну строку LuCI вставляет как HTML, а имена приходят из подписки
function h(tag, attrs, ...children) {
	return E(tag, Object.fromEntries(Object.entries(attrs ?? {}).filter(([ , v ]) => v != null)), flat(children));
}

const flagOf = (name) => name.match(/\p{Regional_Indicator}{2}/u)?.[0];
const isoOf = (flag) => [ ...flag ].map((c) => String.fromCharCode(c.codePointAt(0) - 0x1f1e6 + 65)).join('');
const country = (iso, l) => { try { return new Intl.DisplayNames([ l ], { type: 'region' }).of(iso); } catch (e) { return iso; } };

// «Germany HY2 🇩🇪» -> DE, «HY2»
function parseName(name) {
	const flag = flagOf(name), iso = flag ? isoOf(flag) : null;
	let rest = name.replace(/\p{Regional_Indicator}/gu, ' ');
	for (const l of iso ? [ 'en', 'ru' ] : [])
		rest = rest.replace(new RegExp('(^|\\s)' + country(iso, l).replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(?=\\s|$)', 'i'), ' ');
	return { iso, title: rest.replace(/\s+/g, ' ').trim() || T.plain };
}

function signal(ms) {
	const n = ms == null ? 0 : ms == 0 ? 1 : ms < 200 ? 4 : ms < 400 ? 3 : ms < 900 ? 2 : 1;
	return h('span', { 'class': 'sig num' },
		h('span', { 'class': 'bars ' + (n > 2 ? 'ok' : n == 2 ? 'warn' : 'err'), 'aria-hidden': 'true' }, [ 1, 2, 3, 4 ].map((i) => h('i', { 'class': i <= n ? 'f' : '' }))),
		ms == null ? h('span', { 'class': 'dim' }, T.not_tested) : ms == 0 ? T.no_answer : T.ms.format(ms));
}

const mbit = (bps) => T.mbit.format((bps / 1e6).toLocaleString(lang, { maximumFractionDigits: bps < 1e7 ? 1 : 0 }));
const day = (v) => new Date(v).toLocaleDateString(lang, { day: 'numeric', month: 'long', year: 'numeric' });
const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));

return view.extend({
	handleSave: null,
	handleSaveApply: null,
	handleReset: null,

	load() {
		return Promise.all([ L.resolveDefault(call.status(), null), L.resolveDefault(call.servers(), null) ]);
	},

	act(fn) {
		return fn().catch(() => null).then((r) => {
			if (!r?.ok)
				ui.addTimeLimitedNotification(null, E('p', {}, T.failed), 8000, 'warning');
			return this.refresh().then(() => r);
		});
	},

	// Перерисовка только при изменениях, чтобы не терять фокус и введённую ссылку
	put(box, key, make) {
		key = JSON.stringify(key);
		if (box.roofKey === key)
			return;
		box.roofKey = key;
		const focus = box.contains(document.activeElement) ? document.activeElement.dataset.id : null;
		dom.content(box, flat(make()));
		if (focus)
			[ ...box.querySelectorAll('[data-id]') ].find((e) => e.dataset.id == focus)?.focus();
	},

	refresh() {
		return L.resolveDefault(call.status(), null).then((s) => {
			const stale = s?.linked && (s.revision != this.revision || s.testing != !!this.data?.testing || (s.server ?? null) != (this.data?.selected ?? null));
			return (stale ? L.resolveDefault(call.servers(), null) : Promise.resolve(null)).then((d) => {
				if (d) {
					this.data = d;
					this.revision = s.revision;
				}
				this.draw(s);
			});
		});
	},

	test(kind, names) {
		return call.test(kind, names).catch(() => null).then((r) => {
			this.testError = r?.ok ? null : r?.error == 'busy' ? T.busy : T.errors.other;
			const next = () => this.refresh().then(() => this.data?.testing ? wait(1000).then(next) : null);
			return next();
		});
	},

	button(text, style, fn, attrs) {
		return h('button', { 'class': 'btn2 ' + style, 'click': ui.createHandlerFn(this, fn), ...(attrs ?? {}) }, text);
	},

	hero(s, state) {
		const manual = s?.server != null, parts = manual ? parseName(s.server) : null;
		const facts = [];
		const fact = (k, v) => facts.push(h('div', {}, h('dt', {}, k), h('dd', { 'class': 'num' }, v)));
		if (s?.linked && LIVE.includes(state)) {
			if (s.enabled)
				fact(T.server, manual ? [ parts.iso ? country(parts.iso, lang) : null, parts.iso && parts.title == T.plain ? null : parts.title ].filter(Boolean).join(', ') : T.auto);
			if (s.delay != null)
				fact(T.delay, T.ms.format(s.delay));
			if (s.expires_at)
				fact(T.sub, T.till.format(day(s.expires_at)));
			if (s.traffic_left != null)
				fact(T.traffic, T.gb.format((s.traffic_left / 1073741824).toFixed(1)));
		}
		return [
			h('div', { 'class': 'top' },
				h('div', {},
					h('h3', { 'class': 'word', 'data-state': state }, T[state][0]),
					h('p', {}, manual && state == 'on' ? T.on_manual : manual && state == 'direct' ? T.direct_manual : T[state][1])),
				s?.linked && LIVE.includes(state) ? h('button', { 'class': 'switch', 'role': 'switch', 'data-id': 'switch', 'aria-checked': s.enabled ? 'true' : 'false', 'aria-label': T.switch_label,
					'click': (ev) => { ev.currentTarget.disabled = true; this.heroBox.roofKey = null; return this.act(() => call.enable(!s.enabled)); } }) : null),
			facts.length ? h('dl', { 'class': 'facts' }, facts) : null
		];
	},

	choose(name) {
		return this.act(() => call.choose(name));
	},

	plate(s, d, srv) {
		const sel = d.selected == srv.name, r = d.results[srv.name] ?? {}, p = parseName(srv.name), t = d.testing;
		const measuring = t?.kind == 'speed' && t.names.includes(srv.name);
		return h('div', { 'class': 'srv' + (sel ? ' sel' : ''), 'data-server': srv.name },
			h('button', { 'class': 'pick', 'data-id': 'pick ' + srv.name, 'aria-pressed': sel ? 'true' : 'false', 'aria-label': (p.iso ? country(p.iso, lang) + ', ' : '') + p.title,
				'click': () => sel ? null : this.choose(srv.name) }, p.title),
			h('div', { 'class': 'kind' }, h('span', { 'class': 'badge ' + ({ Hysteria2: 'hy', XHTTP: 'xh', Reality: 're' }[srv.kind] ?? '') }, srv.kind),
				sel ? h('b', {}, s.switching || s.state == 'starting' ? T.connecting : T.chosen) : null),
			signal(r.delay),
			h('div', { 'class': 'spd' },
				h('span', { 'class': 'num' + (r.speed ? '' : ' dim') }, measuring ? T.speed_wait : r.speed == null ? T.speed : r.speed ? mbit(r.speed) : T.speed_bad),
				h('button', { 'data-id': 'speed ' + srv.name, 'disabled': t ? '' : null, 'click': () => this.test('speed', [ srv.name ]) }, r.speed == null ? T.speed_run : T.speed_again)));
	},

	servers(s, d) {
		const list = [ ...d.servers ], auto = list[0]?.auto ? list.shift() : null, lands = new Map();
		for (const srv of list) {
			const iso = srv.auto ? null : parseName(srv.name).iso;
			lands.set(iso, [ ...(lands.get(iso) ?? []), srv ]);
		}
		const order = [ ...lands.keys() ].sort((a, b) => (a == null) - (b == null));
		const pinging = d.testing?.kind == 'ping';
		return [
			h('div', { 'class': 'head' }, h('h3', {}, T.servers),
				list.length ? this.button(pinging ? T.pinging : T.ping, '', () => this.test('ping', []), { 'disabled': d.testing ? '' : null, 'data-id': 'ping' }) : null),
			this.testError ? h('p', { 'class': 'error', 'role': 'alert' }, this.testError) : null,
			auto ? h('div', { 'class': 'srv auto' + (d.selected == null ? ' sel' : ''), 'data-server': '' },
				h('div', {},
					h('button', { 'class': 'pick', 'data-id': 'pick', 'aria-pressed': d.selected == null ? 'true' : 'false', 'click': () => d.selected == null ? null : this.choose('') }, T.auto),
					h('div', { 'class': 'dim' }, T.auto_hint)),
				d.selected == null ? h('div', { 'class': 'kind' }, h('b', {}, s.switching || s.state == 'starting' ? T.connecting : T.chosen)) : null) : null,
			order.map((iso) => h('div', { 'class': 'land' },
				h('h4', {}, iso ? h('span', { 'class': 'iso', 'aria-hidden': 'true' }, iso) : null, iso ? country(iso, lang) : T.other),
				h('div', { 'class': 'grid' }, lands.get(iso).map((srv) => this.plate(s, d, srv)))))
		];
	},

	speed(s, d) {
		const rows = [ [ '@direct', T.direct_row, '' ], [ '@vpn', T.vpn_row, ' vpn' ] ].filter(([ id ]) => id != '@vpn' || s.state == 'on');
		const max = Math.max(1, ...rows.map(([ id ]) => d.results[id]?.speed ?? 0)), t = d.testing;
		const busy = t?.kind == 'speed' && t.names.includes('@direct');
		return [
			h('div', { 'class': 'head' }, h('h4', {}, T.speed_title),
				this.button(busy ? T.speed_wait : T.speed_run, '', () => this.test('speed', rows.map((r) => r[0])), { 'disabled': t ? '' : null, 'data-id': 'speed' })),
			rows.map(([ id, name, cls ]) => {
				const v = d.results[id]?.speed;
				return h('div', { 'class': 'meter' + cls, 'data-meter': id }, h('span', {}, name),
					h('span', { 'class': 'track' }, h('i', { 'style': `width:${v ? Math.max(3, v / max * 100) : 0}%` })),
					h('span', { 'class': 'num' }, v == null ? '' : v ? mbit(v) : T.speed_bad));
			}),
			h('p', { 'class': 'hint' }, T.speed_hint)
		];
	},

	// Запросы с этого устройства, а не с роутера
	checkSites() {
		return Promise.all(SITES.map(([ , url ], i) => {
			const out = this.sites[i], stop = new AbortController(), timer = setTimeout(() => stop.abort(), 10000);
			out.className = 'dim'; out.textContent = T.site_wait;
			return fetch(url + '?' + Date.now(), { mode: 'no-cors', cache: 'no-store', credentials: 'omit', referrerPolicy: 'no-referrer', signal: stop.signal })
				.then(() => [ 'ok', T.site_ok ], () => [ 'err', T.site_bad ])
				.then(([ cls, text ]) => { clearTimeout(timer); out.className = cls; out.textContent = text; });
		}));
	},

	sitesCard() {
		this.sites = SITES.map(() => h('span'));
		return [
			h('div', { 'class': 'head' }, h('h4', {}, T.sites_title), this.button(T.check, '', () => this.checkSites(), { 'data-id': 'sites' })),
			h('ul', { 'class': 'sites', 'aria-live': 'polite', 'data-sites': '' }, SITES.map(([ name, , en ], i) => h('li', {}, h('span', {}, lang == 'en' && en || name), this.sites[i]))),
			h('p', { 'class': 'hint' }, T.check_hint)
		];
	},

	connect() {
		const input = this.subBox.querySelector('input');
		return call.setLink(input.value.trim()).catch(() => null).then((r) => {
			this.linkError = r?.ok ? null : (r?.error ?? 'other');
			if (r?.ok) {
				input.value = '';
				this.changing = false;
			}
			return this.refresh();
		});
	},

	linkForm() {
		return h('div', { 'class': 'link' },
			h('label', { 'for': 'aproxy-roof-link' }, T.link_label),
			h('div', { 'class': 'row' },
				h('input', { 'id': 'aproxy-roof-link', 'data-id': 'link', 'type': 'password', 'autocomplete': 'off', 'spellcheck': 'false', 'aria-describedby': 'aproxy-roof-link-hint',
					'keydown': (ev) => { if (ev.key == 'Enter') this.subBox.querySelector('[data-connect]').click(); } }),
				this.button(T.connect, 'main', () => this.connect(), { 'data-connect': '' })),
			h('p', { 'id': 'aproxy-roof-link-hint', 'class': 'hint' }, T.link_hint),
			this.linkError ? h('p', { 'class': 'error', 'role': 'alert' }, T.errors[this.linkError] ?? T.errors.other) : null);
	},

	askUnlink() {
		ui.showModal(T.unlink_q, [
			h('p', {}, T.unlink_t), h('p', {}, T.unlink_place),
			h('div', { 'class': 'right' },
				h('button', { 'class': 'cbi-button', 'click': ui.hideModal }, T.cancel), ' ',
				h('button', { 'class': 'cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, () => {
					ui.hideModal();
					return this.act(() => call.unlink());
				}) }, T.unlink))
		]);
	},

	subscription(s, state) {
		const form = state == 'unlinked' || state == 'gone' || this.changing;
		const typed = this.subBox.querySelector('input')?.value;
		const out = [
			s?.linked ? h('div', { 'class': 'head' }, h('h3', {}, T.sub), s.sub_at ? h('span', { 'class': 'dim' }, T.updated.format(new Date(s.sub_at * 1000).toLocaleString(lang, { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' }))) : null) : null,
			form ? this.linkForm() : null,
			s?.linked ? h('div', { 'class': 'row', 'style': form ? 'margin-top:16px' : '' },
				this.button(T.reload, '', () => this.act(() => call.refresh().then((r) => wait(3000).then(() => r)))),
				state == 'gone' ? null : this.button(this.changing ? T.cancel : T.change, '', () => { this.changing = !this.changing; this.linkError = null; return this.refresh(); }),
				this.button(T.unlink, 'bad', () => this.askUnlink())) : null
		];
		if (form && typed)
			wait(0).then(() => { const i = this.subBox.querySelector('input'); if (i && !i.value) i.value = typed; });
		return out;
	},

	about(s) {
		const u = this.sawUpdate && !s.updating ? s.update : null;
		const text = s.updating ? T.updating : this.updateError ?? (u ? T.up[u.result] ?? T.up[u.reason] ?? T.up.other : null);
		return [
			h('span', {}, 'Aproxy Roof %s, Xray %s'.format(s.version, s.xray_version)),
			this.button(T.update, '', () => call.update().catch(() => null).then((r) => {
				this.updateError = r?.ok ? null : r?.error == 'busy' ? T.busy : T.failed;
				this.sawUpdate = !!r?.ok;
				return this.refresh();
			}), { 'data-id': 'update', 'disabled': s.updating ? '' : null }),
			text ? h('span', { 'data-update': u?.result ?? '' }, text) : null,
			h('a', { 'href': 'https://github.com/@REPO@/releases', 'target': '_blank', 'rel': 'noreferrer' }, T.news)
		];
	},

	draw(s) {
		const state = !s ? 'stopped' : T[s.state] ? s.state : 'stopped', d = this.data;
		const live = s?.linked && LIVE.includes(state) && d?.servers?.length;
		this.heroBox.className = 'hero' + (state == 'on' ? ' on' : [ 'off', 'unlinked', 'starting' ].includes(state) ? '' : ' warn');
		this.put(this.heroBox, [ state, s?.enabled, s?.server, s?.delay, s?.expires_at, s?.traffic_left ], () => this.hero(s, state));
		for (const box of [ this.serverBox, this.checkBox ])
			box.style.display = live ? '' : 'none';
		if (live) {
			this.put(this.serverBox, [ d, s.switching, s.state, this.testError ], () => this.servers(s, d));
			this.put(this.speedBox, [ d.results['@direct'], d.results['@vpn'], d.testing, s.state ], () => this.speed(s, d));
		} else {
			this.testError = null;
		}
		// Маршрут сменился, старые результаты сбрасываем
		const path = JSON.stringify([ state, s?.server ]);
		if (path != this.path)
			for (const e of this.sites) e.textContent = '';
		this.path = path;
		this.put(this.subBox, [ s?.linked, state == 'unlinked' || state == 'gone' ? state : '', s?.sub_at, this.changing, this.linkError ], () => this.subscription(s, state));
		// Первое подключение: измеряем отклик
		if (live && state == 'on' && !d.testing && !this.pinged && !d.servers.some((x) => d.results[x.name]?.delay != null) && d.servers.length > 1) {
			this.pinged = true;
			this.test('ping', []);
		}
		if (!live)
			this.pinged = false;
		// Только если обновление шло при открытой странице
		this.sawUpdate = this.sawUpdate || !!s?.updating;
		this.put(this.foot, [ s?.version, s?.xray_version, s?.updating, this.sawUpdate && s?.update, this.updateError ], () => s ? this.about(s) : []);
	},

	render([ s, d ]) {
		this.data = d;
		this.revision = s?.revision;
		this.heroBox = h('div', { 'class': 'hero', 'aria-live': 'polite' });
		this.serverBox = h('section');
		this.speedBox = h('div');
		this.checkBox = h('section', {}, h('div', { 'class': 'cols' }, this.speedBox, h('div', {}, this.sitesCard())));
		this.subBox = h('section');
		this.foot = h('div', { 'class': 'foot', 'aria-live': 'polite' });
		const root = h('div', { 'class': 'roof' }, this.heroBox, this.serverBox, this.checkBox, this.subBox, this.foot);
		// Тёмная тема определяется по цвету текста
		const tone = () => { const c = getComputedStyle(root).color.match(/[\d.]+/g); root.classList.toggle('dark', c && +c[0] + +c[1] + +c[2] > 382); };
		requestAnimationFrame(tone);
		matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => requestAnimationFrame(tone));
		this.draw(s);
		poll.add(() => this.refresh(), 3);
		return E([ h('style', {}, CSS), h('h2', {}, 'Aproxy Roof'), root ]);
	}
});
