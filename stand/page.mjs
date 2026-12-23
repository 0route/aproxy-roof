// Страница в Chromium: stand/run.sh -t switch -k, потом PLAYWRIGHT_DIR=/папка/с/node_modules node stand/page.mjs
import { createRequire } from 'module';
const { chromium } = createRequire((process.env.PLAYWRIGHT_DIR ?? import.meta.dirname) + '/')('playwright');
const D = import.meta.dirname + '/../.cache/', errs = [];
const b = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH });
const wide = (page) => page.evaluate(() => document.documentElement.scrollWidth > innerWidth);
for (const [ locale, colorScheme ] of [ [ 'ru-RU', 'light' ], [ 'en-US', 'dark' ] ]) {
	const page = await (await b.newContext({ locale, colorScheme, viewport: { width: 1200, height: 900 } })).newPage();
	page.on('console', (m) => m.type() == 'error' && errs.push(m.text().slice(0, 160) + ' ' + m.location().url));
	page.on('pageerror', (e) => errs.push('JS: ' + e.message));
	const view = async (t) => console.log(`\n[${locale}] ${t}\n` + (await page.locator('.roof').innerText()).replace(/\n+/g, ' | '));
	const shot = (n) => page.screenshot({ path: `${D}page-${n}.png`, fullPage: true });
	const state = (s) => page.locator(`[data-state=${s}]`).waitFor({ timeout: 90000 });
	const idle = async () => { await page.waitForTimeout(1500); await page.waitForFunction(() => !document.querySelector('.roof [data-id=ping]')?.disabled, null, { timeout: 90000 }); };
	const plate = (n) => page.locator(`[data-server="${n}"]`);
	await page.goto('http://127.0.0.1:8099/cgi-bin/luci/admin/services/aproxy-roof');
	await page.locator('input[name=luci_password]').fill('stand');
	await page.keyboard.press('Enter');
	await state('on'); await page.waitForTimeout(4000); await idle(); await view('работает');
	await shot('on-' + locale);
	if (locale != 'ru-RU') continue;
	if (!/мс/.test(await plate('Sweden 🇸🇪').innerText())) errs.push('отклик не измерился сам');

	await plate('Sweden 🇸🇪').locator('[data-id^=speed]').click(); await idle();
	if (!/Мбит/.test(await plate('Sweden 🇸🇪').innerText())) errs.push('скорость сервера не показана');
	if (await plate('Sweden 🇸🇪').evaluate((e) => e.classList.contains('sel'))) errs.push('замер скорости выбрал сервер');
	await page.locator('.cols [data-id=speed]').click(); await idle();
	await page.locator('[data-id=sites]').click();
	await page.locator('[data-sites]').getByText('проверяем').first().waitFor({ state: 'hidden', timeout: 20000 });

	// выбор с клавиатуры
	await plate('Sweden 🇸🇪').locator('.pick').focus(); await page.keyboard.press('Enter');
	await page.locator('.srv.sel[data-server="Sweden 🇸🇪"]').getByText('Выбран').waitFor({ timeout: 60000 }); await state('on'); await page.waitForTimeout(4000);
	console.log('фокус после выбора:', await page.evaluate(() => document.activeElement.dataset.id)); await view('выбран сервер'); await shot('chosen');
	await plate('Finland HY2 🇫🇮').click({ position: { x: 100, y: 50 } }); await state('direct'); await view('сервер не отвечает'); await shot('direct');
	await plate('').click(); await state('on');

	// роутер не ответил
	await page.route('**/ubus/**', (r) => /set_enabled/.test(r.request().postData() ?? '') ? r.abort() : r.continue());
	await page.locator('[role=switch]').click(); await page.getByText('Не получилось. Попробуйте ещё раз.').waitFor({ timeout: 10000 }).catch(() => errs.push('об ошибке действия не сказано')); await page.unroute('**/ubus/**');
	const sw = page.locator('[role=switch]');
	await sw.click(); await state('off'); await view('выключено'); await shot('off');
	await sw.click(); await state('on');
	// обновление Xray
	await page.locator('[data-id=update]').click(); await page.getByText('Обновляем. Это займёт').waitFor({ timeout: 10000 }); if (!await page.locator('[data-id=update]').isDisabled()) errs.push('кнопка обновления доступна во время обновления');
	await page.locator('[data-update=none]').waitFor({ timeout: 90000 }); await view('обновлять нечего');
	await page.setViewportSize({ width: 375, height: 760 }); await shot('phone'); console.log('вылезает по ширине:', await wide(page));
	const small = await page.evaluate(() => [ ...document.querySelectorAll('.roof button') ].filter((e) => e.offsetParent && !e.matches('.pick') && e.getBoundingClientRect().height < 36).map((e) => e.textContent));
	console.log('мелкие кнопки:', small);
	await page.setViewportSize({ width: 1200, height: 900 });

	await page.getByRole('button', { name: 'Отвязать' }).click();
	console.log('\nокно:', await page.locator('.modal').innerText());
	await page.locator('.modal .cbi-button-negative').click(); await state('unlinked'); await shot('unlinked');
	const link = page.locator('#aproxy-roof-link');
	await link.fill('vless://abc'); await page.locator('[data-connect]').click();
	await page.locator('.roof .link [role=alert]').waitFor(); await view('не та ссылка'); await shot('error');
	await link.fill('https://sub.example/s/secret-link-1'); await page.waitForTimeout(4000);
	if (await link.inputValue() != 'https://sub.example/s/secret-link-1') errs.push('обновление страницы стёрло ссылку');
	await page.locator('[data-connect]').click(); await state('on');
	if ((await page.locator('[data-sites]').innerText()).includes('открывается')) errs.push('остались старые результаты проверки сайтов');
}
console.log('\nошибки:', errs);
await b.close();
