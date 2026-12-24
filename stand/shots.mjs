// Снимки для README: стенд с -k, потом PLAYWRIGHT_DIR=… node stand/shots.mjs папка. Данные для показа подставляются в ответы службы
import { createRequire } from 'module';
const { chromium } = createRequire((process.env.PLAYWRIGHT_DIR ?? import.meta.dirname) + '/')('playwright');
const b = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH });
const DELAY = [ 48, 41, 52, 56, 63 ];
for (const [ locale, lang ] of [ [ 'ru-RU', 'ru' ], [ 'en-US', 'en' ] ]) {
	const t = (ru, en) => lang == 'ru' ? ru : en, page = await (await b.newContext({ locale, viewport: { width: 1100, height: 700 } })).newPage();
	const rule = (name, action, ...items) => ({ name, action, enabled: true, items });
	const demo = (x) => {
		if (x?.xray_version)
			Object.assign(x, { delay: 43, via: 'wg0', via_ok: true });
		if (x?.results)
			x.servers.filter((s) => !s.auto).forEach((s, i) => x.results[s.name] = { delay: DELAY[i % DELAY.length] });
		if (x?.singbox)
			Object.assign(x, { via: 'wg0', via_ok: true, dns: 'dnscrypt', dnscrypt: true, on_fail: 'block', part: null, exclude: 'packet', excluded: [ 'Germany Packet-Up' ],
				interfaces: [ { name: 'wan', proto: 'dhcp', up: true }, { name: 'wg0', proto: 'wireguard', up: true } ],
				rules: [ rule(t('Реклама', 'Ads'), 'block', 'ads', 'keyword:adservice'), rule(t('Банк', 'Bank'), 'provider', 'bank.example'), rule(t('Видео и мессенджеры', 'Video and messengers'), 'vpn', 'geosite:youtube', 'geosite:telegram', 'geoip:telegram') ],
				lists: [ { name: 'ads', url: 'https://lists.example/ads.txt', at: Math.floor(Date.now() / 1000) - 7200, count: 48210, codes: [], missing: [] } ],
				devices: [ { mac: '02:00:00:00:00:21', ip: '192.168.1.21', name: t('Телевизор', 'TV') }, { mac: '02:00:00:00:00:35', ip: '192.168.1.35', name: t('Приставка', 'Console') } ],
				skip: [ '02:00:00:00:00:21' ], skip_via: [ '02:00:00:00:00:35' ] });
	};
	await page.route('**/ubus/**', async (r) => {
		const x = await r.fetch().catch(() => null);
		if (!x) return r.abort();
		const j = await x.json().catch(() => null);
		for (const a of [ j ].flat()) demo(a?.result?.[1]);
		await r.fulfill({ response: x, json: j });
	});
	await page.goto('http://127.0.0.1:8099/cgi-bin/luci/admin/services/aproxy-roof');
	await page.locator('input[name=luci_password]').fill('stand'); await page.keyboard.press('Enter');
	await page.locator('[data-state=on]').waitFor({ timeout: 90000 }); await page.waitForTimeout(4000);
	await page.waitForFunction(() => !document.querySelector('.roof [data-id=ping]')?.disabled, null, { timeout: 90000 });
	await page.addStyleTag({ content: '#indicators, footer { visibility:hidden }' });
	for (const [ tab, name ] of [ [ 'main', 'overview' ], [ 'rules', 'rules' ], [ 'set', 'settings' ] ]) {
		await page.locator(`[data-tab=${tab}]`).click(); await page.waitForTimeout(3500); await page.mouse.move(0, 0);
		const box = await page.locator('.roof:not(.dlg)').boundingBox(), y = await page.evaluate(() => scrollY);
		await page.screenshot({ path: `${process.argv[2]}/${name}-${lang}.png`, fullPage: true, clip: { x: 0, y: 0, width: 1100, height: Math.ceil(box.y + y + box.height + 16) } });
	}
}
await b.close();
