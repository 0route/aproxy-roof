// Страница в Chromium: stand/run.sh -t switch -k, потом PLAYWRIGHT_DIR=/папка/с/node_modules node stand/page.mjs
import { createRequire } from 'module';
import { writeFileSync } from 'fs';
const { chromium } = createRequire((process.env.PLAYWRIGHT_DIR ?? import.meta.dirname) + '/')('playwright');
const D = import.meta.dirname + '/../.cache/', errs = [];
const b = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH });
const wide = (page) => page.evaluate(() => document.documentElement.scrollWidth > innerWidth);
for (const [ locale, colorScheme ] of [ [ 'ru-RU', 'light' ], [ 'en-US', 'dark' ] ]) {
	const page = await (await b.newContext({ locale, colorScheme, viewport: { width: 1200, height: 900 } })).newPage();
	page.on('console', (m) => m.type() == 'error' && errs.push(m.text().slice(0, 160) + ' ' + m.location().url));
	page.on('pageerror', (e) => errs.push('JS: ' + e.message));
	const view = async (t) => console.log(`\n[${locale}] ${t}\n` + (await page.locator('.roof:not(.dlg)').innerText()).replace(/\n+/g, ' | '));
	const shot = async (n) => (await page.waitForTimeout(400), page.screenshot({ path: `${D}page-${n}.png`, fullPage: true }));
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

	await plate('Sweden 🇸🇪').locator('[data-id^=ping]').click(); await idle();
	if (!/мс/.test(await plate('Sweden 🇸🇪').innerText())) errs.push('отклик одного сервера не показан');
	if (await plate('Sweden 🇸🇪').evaluate((e) => e.classList.contains('sel'))) errs.push('замер пинга выбрал сервер');
	await page.locator('.roof [data-id=speed]').click(); await idle();

	const site = page.locator('[data-id=site]');
	await page.locator('[data-tab=rules]').click();
	await site.fill('не сайт'); await site.press('Enter'); await page.locator('.roof [role=alert]:visible').waitFor();
	await site.fill('https://vpn.example/watch?v=1'); await site.press('Enter');
	await page.locator('[data-site="vpn.example"]').getByText('Через VPN').waitFor({ timeout: 20000 });
	await page.locator('[data-id="add site"]').scrollIntoViewIfNeeded(); await shot('site'); await page.locator('[data-tab=main]').click();

	// выбор с клавиатуры
	await plate('Sweden 🇸🇪').locator('.pick').focus(); await page.keyboard.press('Enter');
	await page.locator('.srv.sel[data-server="Sweden 🇸🇪"] [aria-pressed=true]').waitFor({ timeout: 60000 }); await state('on'); await page.waitForTimeout(4000);
	console.log('фокус после выбора:', await page.evaluate(() => document.activeElement.dataset.id)); await view('выбран сервер'); await shot('chosen');
	await plate('Finland HY2 🇫🇮').click({ position: { x: 60, y: 8 } }); await state('joining'); await page.locator('.steps .now').waitFor(); await shot('joining'); await page.getByText('Finland HY2 не отвечает, пока работает автовыбор').waitFor({ timeout: 120000 }); await view('сервер не отвечает'); await shot('instead');
	await plate('').click(); await state('on');

	// роутер не ответил
	await page.route('**/ubus/**', (r) => /set_enabled/.test(r.request().postData() ?? '') ? r.abort() : r.continue());
	await page.locator('[role=switch]').click(); await page.getByText('Не получилось. Попробуйте ещё раз.').waitFor({ timeout: 10000 }).catch(() => errs.push('об ошибке действия не сказано')); await page.unroute('**/ubus/**');
	const sw = page.locator('[role=switch]');
	await sw.click(); if (await sw.getAttribute('aria-checked') != 'false') errs.push('переключатель ждёт ответа роутера'); await state('off'); await view('выключено'); await shot('off');
	await sw.click(); await state('on');
	// обновление Xray
	await page.locator('[data-tab=set]').click(); await page.locator('[data-id=update]').click(); await page.getByText('Обновляем. Это займёт').waitFor({ timeout: 10000 }); if (!await page.locator('[data-id=update]').isDisabled()) errs.push('кнопка обновления доступна во время обновления');
	await page.locator('[data-update=none]').waitFor({ timeout: 90000 }); await view('обновлять нечего'); await page.locator('[data-tab=main]').click();
	// правила, списки, прямой маршрут, ядро
	const id = (n) => page.locator(`.roof [data-id="${n}"]`), saved = () => page.locator('.bar').getByText('Сохранено').waitFor({ timeout: 60000 });
	const tab = (n) => page.locator(`[data-tab=${n}]`).click();
	await tab('rules');
	if (!await id('from sub').isChecked() || await id('rest').count()) errs.push('маршрутизация из подписки не включена сразу');
	await id('from sub').uncheck(); await id('rest').selectOption('direct'); await id('from sub').check();
	const ok = () => id('dlg ok').click(), closed = () => page.locator('.dlg').waitFor({ state: 'hidden' });
	await id('add rule').click(); await ok(); await page.locator('.dlg').getByText('Добавьте хотя бы один').waitFor();
	await id('name').fill('Видео'); await id('items').fill('https://www.vpn.example/watch?v=1\nпочта.рф\ngeosite:youtube');
	await page.waitForTimeout(7000); if (!/почта\.рф/.test(await id('items').inputValue())) errs.push('обновление страницы стёрло правило');
	await id('act').selectOption('direct'); await shot('rule-dialog'); await ok(); await closed(); await id('save').click(); await saved(); await view('правило сохранено');
	if (!/vpn\.example, xn--/.test(await page.locator('[data-rule="0"]').innerText())) errs.push('адреса правила не приведены к имени сайта');
	await id('add rule').click(); await id('set Telegram').click(); if (await id('name').inputValue() != 'Telegram' || await id('items').inputValue() != 'geosite:telegram\ngeoip:telegram') errs.push('набор не подставился');
	await id('items').press('End'); await id('set ads').click(); if (await id('act').inputValue() != 'vpn' || await id('set Telegram').getAttribute('aria-pressed') != 'true') errs.push('второй набор сбил правило');
	await shot('rule-sets'); await id('set Telegram').click(); if (await id('items').inputValue() != 'geosite:category-ads-all') errs.push('набор не убрался');
	await id('dlg cancel').click(); await closed();
	await id('add rule').click(); await id('name').fill('Игры'); await id('items').fill('direct.example'); await id('rule fail').selectOption('block'); await shot('rule-fail'); await ok(); await closed();
	if (!/без VPN: закрыть/.test(await page.locator('[data-rule="1"]').innerText())) errs.push('действие при обрыве не показано'); await id('save').click(); await page.locator('.bar').getByText('Применяем').waitFor({ timeout: 10000 }); await saved();
	// серверы пропали: правила действуют
	const stand = (c) => writeFileSync(D + '../.run/cmd', c);
	stand('vpn.stop()'); await page.getByText('Ваши правила продолжают действовать').waitFor({ timeout: 120000, state: 'attached' }); await tab('main'); await shot('reserve'); stand('vpn.start()'); await state('on'); await tab('rules');
	// выключение с правилом «закрыть»: предупреждение, потом статус
	await tab('main'); await sw.click(); await page.locator('.dlg').getByText('не будут открываться').waitFor(); await shot('turn-off'); await id('dlg cancel').click(); await closed(); if (await sw.getAttribute('aria-checked') != 'true') errs.push('отмена выключила VPN');
	await sw.click(); await ok(); await closed(); await state('off'); await page.getByText('остальное идёт через провайдера').waitFor({ timeout: 20000 }); await page.waitForTimeout(12000); await shot('off-shut'); await sw.click(); await state('on'); await tab('rules');
	await id('edit 1').click(); if (await id('rule fail').inputValue() != 'block') errs.push('действие при обрыве не сохранилось'); await id('dlg del').click(); await closed(); await id('save').click(); await saved();
	// роутер пропал из сети
	await page.route('**/ubus/**', (r) => r.abort()); await page.getByText('Роутер не отвечает').waitFor({ timeout: 40000, state: 'attached' }); await page.unroute('**/ubus/**'); await tab('main'); await state('on'); await tab('rules');
	await id('add rule').click(); await id('set gov').click(); if (await id('act').inputValue() != 'direct') errs.push('действие набора не подставилось'); await id('dlg cancel').click(); await closed();
	await id('add rule').click(); await id('items').fill('не сайт'); await ok(); await id('save').click(); await page.locator('.bar').getByText('Не понимаем запись').waitFor({ timeout: 10000 });
	await id('edit 1').click(); await id('dlg del').click(); await closed(); await id('add list').click(); await id('lname').fill('my'); await id('lurl').fill('https://aproxy.net/aproxy-roof/install.sh'); await ok(); await id('save').click(); await saved();
	await page.locator('[data-list="0"]').getByText('не текстовый список').waitFor({ timeout: 60000 }); await shot('rules');
	await id('edit 0').click(); await page.keyboard.press('Escape'); await closed();
	await page.setViewportSize({ width: 375, height: 760 }); console.log('настройки вылезают по ширине:', await wide(page)); await shot('rules-phone'); await id('edit 0').click(); await shot('dialog-phone'); await id('dlg cancel').click(); await page.setViewportSize({ width: 1200, height: 900 });
	const pick = async (row, v) => { await id(row).click(); await id('opt ' + v).check(); await ok(); await closed(); };
	await tab('set'); await id('tunnel').click(); await id('tunnel conf').fill('x'); await ok(); await page.getByText('Не похоже на файл WireGuard').waitFor({ timeout: 10000 }); await shot('tunnel'); await id('dlg cancel').click();
	await tab('rules'); await id('add device').click(); await ok(); await page.locator('.dlg').getByText('Выберите хотя бы одно').waitFor(); const dev = page.locator('[data-id^="dev "]').first(); await dev.check(); await shot('device'); await ok(); await closed();
	await page.locator('[data-dev]').getByText('Через провайдера').waitFor(); await page.locator('[data-id^="device "]').first().click(); await id('opt direct').check(); await ok(); await closed(); await page.locator('[data-dev]').getByText('Прямой маршрут').waitFor(); await id('save').click(); await saved(); await shot('rules-full');
	await page.locator('[data-id^="device "]').first().click(); await id('dlg del').click(); await closed(); if (await page.locator('[data-dev]').count()) errs.push('устройство не удалилось');
	await tab('set'); await id('exclude').click(); await id('exclude text').fill('('); await ok(); await page.locator('.dlg').getByText('Проверьте скобки').waitFor(); await id('exclude text').fill('sweden'); await ok(); await closed();
	await id('on fail').click(); await id('fail via').selectOption('wan'); if (!await id('opt via').isChecked()) errs.push('выбор подключения не включил вариант'); await shot('fail'); await id('dlg cancel').click(); await closed();
	await pick('keep', 'yes'); await pick('keep', 'no'); await pick('on fail', 'block'); await id('save').click(); await saved(); await page.getByText('Подходят: Sweden').waitFor({ timeout: 10000 }); await shot('set-block');
	await id('exclude').click(); await id('exclude text').fill(''); await ok(); await closed(); await pick('on fail', 'direct');
	await tab('rules'); await id('ledit 0').click(); await id('dlg del').click(); await id('edit 0').click(); await id('dlg del').click(); await tab('set'); await id('via').click(); await shot('via'); await id('opt wan').check(); await ok(); await closed(); await id('save').click(); await saved();
	await tab('log'); await page.locator('.logs').getByText('LAN traffic: VPN').first().waitFor({ timeout: 10000 }); await shot('log');
	await tab('main'); await state('on'); await page.locator('.facts').getByText('Прямой маршрут').waitFor({ timeout: 30000 });
	await tab('set'); await pick('via', ''); await id('save').click(); await saved(); await tab('set'); await shot('set'); await page.setViewportSize({ width: 375, height: 760 }); console.log('настройки вылезают по ширине:', await wide(page)); await shot('set-phone'); await page.setViewportSize({ width: 1200, height: 900 }); await tab('main'); await state('on');
	await page.setViewportSize({ width: 375, height: 760 }); await shot('phone'); console.log('вылезает по ширине:', await wide(page));
	const small = await page.evaluate(() => [ ...document.querySelectorAll('.roof button') ].filter((e) => e.offsetParent && !e.matches('.pick') && e.getBoundingClientRect().height < 36).map((e) => e.textContent));
	console.log('мелкие кнопки:', small);
	await page.setViewportSize({ width: 1200, height: 900 });

	await tab('set'); await page.getByRole('button', { name: 'Отвязать' }).click();
	console.log('\nокно:', await page.locator('.modal').innerText());
	await page.locator('.modal .cbi-button-negative').click(); await state('unlinked'); await shot('unlinked');
	const link = page.locator('#aproxy-roof-link');
	await link.fill('vless://abc'); await page.locator('[data-connect]').click();
	await page.locator('.roof .link [role=alert]').waitFor(); await view('не та ссылка'); await shot('error');
	await link.fill('https://sub.example/s/secret-link-1'); await page.waitForTimeout(4000);
	if (await link.inputValue() != 'https://sub.example/s/secret-link-1') errs.push('обновление страницы стёрло ссылку');
	await page.locator('[data-connect]').click(); await state('on');
}
console.log('\nошибки:', errs);
await b.close();
