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
	route: rpc.declare({ object: 'aproxy-roof', method: 'route', params: [ 'host' ] }),
	refresh: rpc.declare({ object: 'aproxy-roof', method: 'refresh' }),
	update: rpc.declare({ object: 'aproxy-roof', method: 'update' }),
	settings: rpc.declare({ object: 'aproxy-roof', method: 'settings' }),
	saveSettings: rpc.declare({ object: 'aproxy-roof', method: 'set_settings', params: [ 'engine', 'via', 'ports', 'dns', 'rest', 'rules', 'lists', 'skip', 'skip_via', 'exclude', 'on_fail', 'keep' ] }),
	log: rpc.declare({ object: 'aproxy-roof', method: 'log' }),
	setLog: rpc.declare({ object: 'aproxy-roof', method: 'set_log', params: [ 'level' ] }),
	addTunnel: rpc.declare({ object: 'aproxy-roof', method: 'add_tunnel', params: [ 'conf' ] }),
	delTunnel: rpc.declare({ object: 'aproxy-roof', method: 'del_tunnel', params: [ 'name' ] }),
	updateLists: rpc.declare({ object: 'aproxy-roof', method: 'update_lists', params: [ 'core' ] }),
	enable: rpc.declare({ object: 'aproxy-roof', method: 'set_enabled', params: [ 'enabled' ] })
};

const TEXT = {
	ru: {
		unlinked: [ 'Роутер не подключён', 'Вставьте ссылку на подписку, и VPN заработает для всех устройств дома.' ],
		starting: [ 'Подключаемся', 'Интернет пока работает напрямую.' ],
		on: [ 'Работает', 'Устройства дома подключены через VPN.' ],
		direct: [ 'Нет связи с серверами VPN', 'Интернет работает напрямую. Роутер сам подключится, когда связь появится.' ],
		lost: [ 'Роутер не отвечает', 'Проверьте, что вы в домашней сети. Страница сама обновится, когда связь вернётся.' ],
		no_internet: [ 'Нет интернета от провайдера', 'Проверьте кабель и оплату интернета. VPN подключится сам, когда интернет появится.' ],
		off: [ 'Выключено', 'Интернет работает напрямую.' ],
		expired: [ 'Подписка закончилась', 'Интернет работает напрямую. Продлите подписку, и роутер подключится сам.' ],
		places: [ 'Все места заняты', 'Интернет работает напрямую. Освободите место в подписке, и роутер подключится сам.' ],
		no_hwid: [ 'Подписка не приняла роутер', 'Интернет работает напрямую. Напишите в поддержку вашего VPN.' ],
		gone: [ 'Ссылка больше не работает', 'Интернет работает напрямую. Скопируйте новую ссылку и вставьте её сюда.' ],
		stopped: [ 'Aproxy Roof не запущен', 'Интернет работает напрямую. Перезагрузите роутер.' ],
		on_manual: 'Устройства дома подключены через выбранный сервер.', direct_manual: 'Выбранный сервер не отвечает, интернет работает напрямую. Включите автовыбор или возьмите другой сервер.',
		server: 'Сервер', delay: 'Пинг', sub: 'Подписка', traffic: 'Осталось', ms: '%d мс', gb: '%s ГБ', till: 'до %s', auto: 'Автовыбор',
		auto_hint: 'Роутер сам берёт сервер, который отвечает лучше других.', servers: 'Серверы', other: 'Другие', ping: 'Проверить пинг всех', pinging: 'Проверяем', no_answer: 'нет ответа',
		connecting: 'Подключаемся', ping_of: 'Проверить пинг: %s', ping_one: 'Проверить пинг', speed_run: 'Измерить', speed_wait: 'Качаем', speed_bad: 'не скачалось', mbit: '%s Мбит/с',
		 speed_title: 'Скорость интернета', speed_hint: 'Скачиваем файл около 10 секунд: напрямую с %s, через VPN с %s.', direct_row: 'Напрямую', vpn_row: 'Через VPN',
		sites: 'Куда идёт сайт', sites_hint: 'Покажет, через что открывается сайт и по какому правилу. Правки учитываются после сохранения.', site_label: 'Сайт', site_add: 'Проверить', site_drop: 'Убрать %s',
		site_bad: 'Не похоже на адрес сайта. Пример: youtube.com', site_wait: 'проверяем', site_fail: 'не получилось',
		route: { vpn: 'Через VPN', direct: 'Напрямую', provider: 'Через провайдера', block: 'Заблокирован', off: 'Напрямую' }, through: 'Через %s', past: 'Через провайдера, мимо %s',
		why: { own: 'ваше правило', named: 'ваше правило «%s»', rest: 'весь остальной трафик', sub: 'правила подписки', service: 'адрес нужен самому роутеру', off: 'VPN сейчас не работает' },
		change: 'Сменить ссылку', reload: 'Обновить подписку', updated: 'Обновлена %s', busy: 'Уже идёт другая проверка. Дождитесь её конца.', failed: 'Не получилось. Попробуйте ещё раз.', switch_label: 'VPN для дома',
		link_label: 'Ссылка на подписку', link_hint: 'Та же, что в приложении на телефоне. Начинается с https://', ad: 'Aproxy Roof работает с любой подпиской. VPN от его авторов:', buy: 'Купить подписку можно на', connect: 'Подключить',
		 unlink: 'Отвязать', cancel: 'Отмена',
		unlink_q: 'Отвязать роутер?', unlink_t: 'Устройства дома перестанут работать через VPN. Чтобы подключить роутер снова, понадобится ссылка.',
		unlink_place: 'Место в подписке освободится, когда вы удалите роутер из списка устройств там, где оформляли подписку.',
		update: 'Обновить Xray', updating: 'Обновляем. Это займёт несколько минут, VPN ненадолго прервётся.', version: 'Версия', news: 'Новые версии Aproxy Roof на GitHub',
		up: { none: 'Стоит последняя версия Xray.', installed: 'Xray обновлён.', rolled_back: 'Новый Xray не заработал, вернули прежний.',
			no_space: 'На роутере мало места для нового Xray.', download: 'Не удалось скачать. Проверьте интернет и попробуйте ещё раз.', other: 'Обновить не получилось, работает прежняя версия.' },
		via_fact: 'Прямой маршрут', via_lost: 'через провайдера, %s не отвечает',
		direct_engine: 'sing-box не подошёл к этой подписке, интернет работает напрямую. Откройте «Настройки» и выберите ядро Xray.',
		tabs: { main: 'Обзор', rules: 'Правила', set: 'Настройки', log: 'Журнал' }, sections: 'Разделы', save: 'Сохранить', discard: 'Не сохранять', unsaved: 'Изменения не сохранены', saved: 'Сохранено',
		rules: 'Свои правила', rules_hint: 'Срабатывает первое подходящее правило сверху. Они важнее правил подписки.', no_rules: 'Своих правил нет, сайты идут по правилам подписки.',
		add_rule: 'Добавить правило', sets_label: 'Готовые наборы', sets: { ai: 'ИИ', blocked: 'Заблокированное в России', gov: 'Госуслуги и MAX', banks: 'Банки', ru: 'Российские сайты', ads: 'Реклама' }, act: { vpn: 'Через VPN', direct: 'Напрямую', provider: 'Через провайдера', block: 'Блокировать' }, act_label: 'Что делать', rule_name: 'Название', items: 'Сайты, адреса и списки, по одному в строке',
		items_hint: 'Например: youtube.com, 1.2.3.0/24, geosite:telegram, geoip:ru. Свой список: имя или имя:раздел.', enabled: 'Включено', off_mark: 'выключено', remove: 'Удалить', higher: 'Выше', empty_rule: 'Пустое правило', more_items: 'и ещё %d',
		rest: 'Весь остальной трафик', rest_label: 'Куда', from_sub: 'Брать маршрутизацию из подписки', from_sub_hint: 'Подписка решает, какие сайты открывать через VPN, а какие напрямую. Без галочки работают только ваши правила.',
		stock_missing: 'Таких разделов нет, правила с ними пропускаются: %s', stock_error: 'Не все разделы списков скачались, правила с ними пока не действуют. Роутер повторит сам.', lists: 'Списки', lists_hint: 'Файлы geosite.dat и geoip.dat или текст с сайтами и адресами. Обновляются раз в неделю.', add_list: 'Добавить список', reload_lists: 'Обновить списки', new_list: 'Новый список', edit_list: 'Список', new_rule: 'Новое правило', edit_rule: 'Правило', add: 'Добавить', done: 'Готово', no_items: 'Добавьте хотя бы один сайт, адрес или список.', list_name_hint: 'Маленькие латинские буквы и цифры. По этому имени список вписывают в правило.', list_name: 'Имя', list_url: 'Ссылка',
		list_state: 'Записей: %d, обновлён %s', list_dat: 'Разделов: %d, обновлён %s', list_wait: 'Скачиваем', list_new: 'Скачается после сохранения', list_missing: 'В файле нет раздела: %s',
		list_errors: { download: 'Не скачался. Проверьте ссылку.', bad: 'Это не geosite.dat, не geoip.dat и не текстовый список.', too_big: 'Выбранные разделы слишком большие.', no_space: 'На роутере мало места.', other: 'Не удалось загрузить.' },
		via: 'Прямой маршрут', via_auto: 'Обычный интернет', via_off: 'выключен', via_hint: 'Отсюда уходят прямые сайты и соединения с серверами VPN. Если подключение перестанет отвечать, роутер временно перейдёт на провайдера.',
		tunnel: 'Добавить WireGuard или AmneziaWG', tunnel_label: 'Содержимое файла .conf', tunnel_hint: 'Появится интерфейс apr_wg0 или apr_awg0. Прежний с таким именем заменится. Если на роутере нет поддержки туннеля, она поставится сама, сеть при этом перезапустится. AmneziaWG берётся из github.com/Slava-Shchipunov/awg-openwrt.', part_wait: 'Ставим %s. Это займёт около минуты.', part_done: 'Интерфейс %s создан. Выберите его в прямом маршруте и сохраните.', tunnel_add: 'Создать интерфейс', tunnel_del: 'Удалить %s', tunnel_q: 'Удалить %s?', tunnel_t: 'Туннель и его ключи сотрутся с роутера. Чтобы вернуть его, понадобится файл .conf.',
		tunnel_errors: { conf: 'Не похоже на файл WireGuard или AmneziaWG. Нужны разделы [Interface] и [Peer] с одним сервером.', busy: 'Роутер занят обновлением. Подождите минуту и повторите.', no_space: 'На роутере мало места.', no_build: 'Для этой версии OpenWrt нет готового AmneziaWG.', download: 'Поддержка туннеля не скачалась. Попробуйте ещё раз.', other: 'Не удалось создать интерфейс. Попробуйте ещё раз.' },
		ports: 'Запасные порты сервера', ports_hint: 'Через запятую, если сервер отвечает на нескольких портах. Когда один перестанет работать, роутер попробует следующий.',
		
		blocked: 'Интернет для устройств дома закрыт, пока VPN не заработает. Так выбрано в настройках.',
		spare: 'VPN не отвечает, интернет пока идёт через %s. Роутер сам вернётся на VPN.',
		on_fail: 'Если VPN не работает', fail_direct: 'Пускать напрямую', fail_via: 'Перенаправить на %s', fail_via_hint: 'Пока VPN не заработает, дом выходит через это подключение. Если не работает и оно, интернет закрыт. Имена сайтов роутер в это время спрашивает как обычно, у провайдера.', fail_block: 'Закрыть интернет', fail_direct_hint: 'Интернет не пропадёт, но сайты увидят ваш настоящий адрес.', fail_block_hint: 'Пока VPN не заработает, интернета дома не будет, кроме устройств без VPN. Если выключить VPN кнопкой, закрыты будут только сайты из правил «Через VPN». Страница роутера откроется по его адресу. Сразу после включения роутера, до запуска службы, трафик несколько секунд может идти напрямую.',
		exclude: 'Исключить из автовыбора', exclude_hint: 'Регулярное выражение по имени сервера, например «ОБХОД|[0-9]+ *Гб» для серверов с лимитом трафика. Вручную такой сервер выбрать можно.', excluded: 'Подходят: %s', excluded_none: 'Ни один сервер не подходит.',
		log_from: 'Источник', log_all: 'Все', log_core: 'Xray или sing-box', log_level: 'Подробность', log_level_error: 'Уровень не сохранился. Попробуйте ещё раз.', log_hint: 'Новое сверху, хранится в памяти до перезагрузки роутера. Смена подробности перезапускает ядро, связь прервётся на несколько секунд. На info и debug видны адреса открытых сайтов.', log_save: 'Скачать', log_empty: 'Записей пока нет.', log_error: 'Журнал не открылся. Обновите страницу.',
		no_devices: 'Других устройств роутер пока не видит.', 
		dns: 'DNS для прямых сайтов', dns_provider: 'Провайдера', dns_crypt: 'dnscrypt-proxy2, с шифрованием', dns_error: 'dnscrypt-proxy2 не установился, спрашиваем у провайдера.', dns_hint: 'Если dnscrypt-proxy2 на роутере нет, он поставится сам, 13 МБ, с серверами Quad9, Cloudflare и Google: когда один не отвечает, работают другие. Адреса сайтов, открытых через VPN, провайдер не видит в любом случае. Если dnscrypt-proxy2 не ответит, спросим у провайдера.',
		engine: 'Ядро', xray_hint: 'Подходит почти всем.', sb_hint: 'Сборка sing-box-extended с GitHub, скачивается отдельно, %d МБ. Занимает больше памяти.', sb_wait: 'Скачиваем sing-box. Пока работает Xray.', sb_update: 'Обновить sing-box до %s',
		sb_errors: { no_space: 'На роутере мало места для sing-box, работает Xray.', other: 'sing-box не скачался, работает Xray.' }, retry: 'Повторить',
		bad: { exclude: 'В выражении для автовыбора ошибка. Проверьте скобки.', item: 'Не понимаем запись «%s». Нужен сайт, адрес, geosite:раздел, geoip:раздел или имя списка.', list_name: 'Имя списка «%s» не подходит. Нужны маленькие латинские буквы и цифры, без повторов.', list_url: 'У списка «%s» неверная ссылка. Она начинается с https://', rule: 'Правило «%s» пустое. Добавьте сайты или удалите его.', many: 'Слишком много записей. Соберите их в список и дайте ссылку на него.', via: 'Интерфейс «%s» не подходит.', dns: 'dnscrypt-proxy2 не найден на роутере.', ports: 'Неверные порты. Нужны числа от 1 до 65535, не больше 16.', other: 'Не удалось сохранить. Попробуйте ещё раз.' },
		joining: 'Подключаемся', joining_to: 'Подключаемся: %s', stages: { prepare: 'Готовим настройки', start: 'Запускаем ядро', check: 'Проверяем связь' }, turning_off: 'Выключаем', turn_off: 'Выключить VPN?', turn_off_ok: 'Выключить', turn_off_text: 'Сайты из правил «Через VPN», для которых выбрано «Закрыть», не будут открываться, пока вы не включите VPN. Остальное пойдёт через провайдера. При переключении интернет пропадёт на несколько секунд.', off_shut: 'Сайты из правил «Через VPN» закрыты, остальное идёт через провайдера.',
		instead: '%s не отвечает, пока работает %s. Роутер вернётся на него сам.', instead_auto: '%s не отвечает, пока работает автовыбор. Роутер вернётся на него сам.', connected: 'Подключён', no_link: 'Не отвечает', in_use: 'Работает сейчас',
		rules_live: 'Ваши правила продолжают действовать.', rest_direct: 'Остальное, что шло через VPN, идёт напрямую.', rest_blocked: 'Остальное, что шло через VPN, закрыто.', rest_spare: 'Остальное, что шло через VPN, идёт через %s.',
		applying: 'Применяем', applied: 'Сохранено и работает',
		rule_fail: 'Если VPN не работает', rule_fail_same: 'Как в настройках: %s', rule_fail_note: 'без VPN: %s', rule_fail_hint: 'Действует, когда серверы не отвечают. «Закрыть» действует и при выключенном VPN. Общая настройка для остальных сайтов: «Настройки», «Если VPN не работает». С вариантом «Закрыть» на время перезапуска ядра закрывается весь интернет, обычно на несколько секунд.',
		fails: { direct: 'напрямую', provider: 'через провайдера', block: 'закрыть' },
		keep: 'Если выбранный сервер не отвечает', keep_no: 'Временно взять другой', keep_no_hint: 'Роутер переподключится, потом перейдёт на автовыбор или другой сервер. Когда выбранный ответит, вернётся на него.', keep_yes: 'Ждать этот сервер', keep_yes_hint: 'Другие серверы не используются. Пока он молчит, действует настройка «Если VPN не работает».',
		errors: {
			link: 'Это не похоже на ссылку подписки. Скопируйте её целиком, она начинается с https://',
			offline: 'Сервер подписки не отвечает. Проверьте интернет и попробуйте ещё раз.',
			bad: 'По этой ссылке нет настроек для роутера. Проверьте, что скопировали ссылку на подписку, а не на один сервер.',
			gone: 'Такой подписки нет. Возможно, ссылку сменили: скопируйте новую.',
			expired: 'Подписка закончилась. Продлите её и вставьте ссылку ещё раз.',
			places: 'Все места заняты. Освободите место в подписке и попробуйте ещё раз.',
			no_hwid: 'Подписка не приняла роутер. Напишите в поддержку вашего VPN.',
			other: 'Не получилось подключиться. Попробуйте ещё раз.'
		},
		devices: 'Устройства без VPN',
		devices_hint: 'Телевизор, приставка или рабочий ноутбук, которым VPN мешает. Правила и блокировка рекламы на них не действуют.',
		add_device: 'Добавить устройство',
		dev_provider: 'Обычный интернет с вашим адресом.',
		dev_direct: 'Это прямой маршрут из настроек. Если он не отвечает или VPN выключен, устройство идёт через провайдера.',
		dev_direct_off: 'Сейчас это обычный интернет. Другое подключение выбирается в «Настройках».',
		dev_none: 'Выберите хотя бы одно устройство.',
		mac_hint: 'Если телефон меняет MAC-адрес, отключите это в настройках его Wi-Fi.',
		group_vpn: 'VPN',
		group_direct: 'Трафик без VPN',
		group_direct_hint: 'Как открываются сайты, которым VPN не нужен.',
		group_app: 'Программа',
		fail_via_opt: 'Перенаправить на другое подключение',
		exclude_label: 'Имя сервера',
		dns_provider_hint: 'Работает сразу. Провайдер видит имена прямых сайтов.',
		via_auto_hint: 'Через провайдера.'
	},
	en: {
		unlinked: [ 'Router is not connected', 'Paste your subscription link and the VPN will work for every device at home.' ],
		starting: [ 'Connecting', 'The internet works directly for now.' ],
		on: [ 'On', 'Your home devices are connected through the VPN.' ],
		direct: [ 'Can’t reach the VPN servers', 'The internet works directly. The router will reconnect by itself.' ],
		lost: [ 'The router is not responding', 'Make sure you are on the home network. The page will refresh by itself when the connection is back.' ],
		no_internet: [ 'No internet from the provider', 'Check the cable and the provider’s bill. The VPN will connect by itself when the internet is back.' ],
		off: [ 'Off', 'The internet works directly.' ],
		expired: [ 'Subscription ended', 'The internet works directly. Renew the subscription and the router will reconnect by itself.' ],
		places: [ 'All device slots are taken', 'The internet works directly. Free up a slot in your subscription and the router will reconnect by itself.' ],
		no_hwid: [ 'The subscription did not accept the router', 'The internet works directly. Contact your VPN support.' ],
		gone: [ 'The link no longer works', 'The internet works directly. Copy the new link and paste it here.' ],
		stopped: [ 'Aproxy Roof is not running', 'The internet works directly. Restart the router.' ],
		on_manual: 'Your home devices are connected through the server you chose.', direct_manual: 'The chosen server does not answer, the internet works directly. Turn on automatic choice or pick another server.',
		server: 'Server', delay: 'Ping', sub: 'Subscription', traffic: 'Left', ms: '%d ms', gb: '%s GB', till: 'until %s', auto: 'Automatic',
		auto_hint: 'The router picks the server that answers best.', servers: 'Servers', other: 'Other', ping: 'Ping all', pinging: 'Checking', no_answer: 'no answer',
		connecting: 'Connecting', ping_of: 'Check ping: %s', ping_one: 'Check ping', speed_run: 'Measure', speed_wait: 'Downloading', speed_bad: 'download failed', mbit: '%s Mbit/s',
		 speed_title: 'Internet speed', speed_hint: 'Downloads a file for about 10 seconds: directly from %s, through the VPN from %s.', direct_row: 'Direct', vpn_row: 'Through VPN',
		sites: 'Where a website goes', sites_hint: 'Shows how a website is opened and by which rule. Changes count once they are saved.', site_label: 'Website', site_add: 'Check', site_drop: 'Remove %s',
		site_bad: 'This is not a website address. Example: youtube.com', site_wait: 'checking', site_fail: 'failed',
		route: { vpn: 'Through VPN', direct: 'Directly', provider: 'Through the provider', block: 'Blocked', off: 'Directly' }, through: 'Through %s', past: 'Through the provider, bypassing %s',
		why: { own: 'your rule', named: 'your rule “%s”', rest: 'all other traffic', sub: 'subscription rules', service: 'the router needs this address', off: 'the VPN is not working now' },
		change: 'Change the link', reload: 'Update subscription', updated: 'Updated %s', busy: 'Another check is running. Wait until it ends.', failed: 'That did not work. Please try again.', switch_label: 'VPN at home',
		link_label: 'Subscription link', link_hint: 'The same one you use in the phone app. It starts with https://', ad: 'Aproxy Roof works with any subscription. VPN from its authors:', buy: 'Buy a subscription at', connect: 'Connect',
		 unlink: 'Unlink', cancel: 'Cancel',
		unlink_q: 'Unlink the router?', unlink_t: 'Home devices will stop using the VPN. You will need the link to connect the router again.',
		unlink_place: 'The device slot becomes free after you remove the router from the device list where you got the subscription.',
		update: 'Update Xray', updating: 'Updating. This takes a few minutes, the VPN will pause briefly.', version: 'Version', news: 'New Aproxy Roof versions on GitHub',
		up: { none: 'Xray is up to date.', installed: 'Xray has been updated.', rolled_back: 'The new Xray did not work, the previous one is back.',
			no_space: 'Not enough space on the router for the new Xray.', download: 'Download failed. Check the internet connection and try again.', other: 'The update failed, the previous version is still in use.' },
		via_fact: 'Direct route', via_lost: 'through the provider, %s is not responding',
		direct_engine: 'sing-box does not work with this subscription, the internet works directly. Open Settings and switch the core to Xray.',
		tabs: { main: 'Overview', rules: 'Rules', set: 'Settings', log: 'Log' }, sections: 'Sections', save: 'Save', discard: 'Discard', unsaved: 'Changes are not saved', saved: 'Saved',
		rules: 'Your rules', rules_hint: 'The first matching rule from the top applies. They take priority over the subscription rules.', no_rules: 'No rules of your own, websites follow the subscription rules.',
		add_rule: 'Add a rule', sets_label: 'Ready-made sets', sets: { ai: 'AI', blocked: 'Blocked in Russia', gov: 'Russian state services and MAX', banks: 'Russian banks', ru: 'Russian websites', ads: 'Ads' }, act: { vpn: 'Through VPN', direct: 'Directly', provider: 'Through the provider', block: 'Block' }, act_label: 'Action', rule_name: 'Name', items: 'Websites, addresses and lists, one per line',
		items_hint: 'For example: youtube.com, 1.2.3.0/24, geosite:telegram, geoip:ru. Your own list: name or name:section.', enabled: 'Enabled', off_mark: 'disabled', remove: 'Delete', higher: 'Move up', empty_rule: 'Empty rule', more_items: 'and %d more',
		rest: 'All other traffic', rest_label: 'Where to', from_sub: 'Take routing from the subscription', from_sub_hint: 'The subscription decides which websites go through the VPN and which go directly. Without this, only your own rules apply.',
		stock_missing: 'These sections do not exist, rules with them are skipped: %s', stock_error: 'Some list sections were not downloaded, rules with them do not work yet. The router will retry.', lists: 'Lists', lists_hint: 'geosite.dat and geoip.dat files or plain text with websites and addresses. Updated once a week.', add_list: 'Add a list', reload_lists: 'Update lists', new_list: 'New list', edit_list: 'List', new_rule: 'New rule', edit_rule: 'Rule', add: 'Add', done: 'Done', no_items: 'Add at least one website, address or list.', list_name_hint: 'Lowercase Latin letters and digits. Use this name in a rule.', list_name: 'Name', list_url: 'Link',
		list_state: 'Entries: %d, updated %s', list_dat: 'Sections: %d, updated %s', list_wait: 'Downloading', list_new: 'Will be downloaded after you save', list_missing: 'No such section in the file: %s',
		list_errors: { download: 'Download failed. Check the link.', bad: 'This is not geosite.dat, geoip.dat or a text list.', too_big: 'The chosen sections are too large.', no_space: 'Not enough space on the router.', other: 'Could not load the list.' },
		via: 'Direct route', via_auto: 'Regular internet', via_off: 'off', via_hint: 'Direct websites and connections to VPN servers leave from here. If this connection stops responding, the router temporarily switches to the provider.',
		tunnel: 'Add WireGuard or AmneziaWG', tunnel_label: 'Contents of the .conf file', tunnel_hint: 'Creates the interface apr_wg0 or apr_awg0. An existing one with this name is replaced. Missing tunnel support is installed automatically and the network restarts. AmneziaWG comes from github.com/Slava-Shchipunov/awg-openwrt.', part_wait: 'Installing %s. It takes about a minute.', part_done: 'The interface %s is created. Choose it in the direct route and save.', tunnel_add: 'Create the interface', tunnel_del: 'Delete %s', tunnel_q: 'Delete %s?', tunnel_t: 'The tunnel and its keys will be erased from the router. You will need the .conf file to bring it back.',
		tunnel_errors: { conf: 'This does not look like a WireGuard or AmneziaWG file. It needs [Interface] and [Peer] sections with one server.', busy: 'The router is busy with an update. Wait a minute and try again.', no_space: 'Not enough space on the router.', no_build: 'There is no AmneziaWG build for this OpenWrt version.', download: 'Tunnel support was not downloaded. Please try again.', other: 'Could not create the interface. Please try again.' },
		ports: 'Spare server ports', ports_hint: 'Comma-separated, if the server answers on several ports. When one stops working, the router tries the next.',
		
		blocked: 'The internet is closed for home devices until the VPN works. This is chosen in the settings.',
		spare: 'The VPN does not respond, traffic goes through %s for now. The router will switch back to the VPN by itself.',
		on_fail: 'If the VPN is down', fail_direct: 'Go directly', fail_via: 'Switch to %s', fail_via_hint: 'Until the VPN works, home devices go through this connection. If it is down too, the internet is closed. During this time the router looks up website names as usual, at your provider.', fail_block: 'Close the internet', fail_direct_hint: 'The internet stays on, but websites will see your real address.', fail_block_hint: 'Until the VPN works there is no internet at home, except for devices without VPN. If you turn the VPN off yourself, only websites from “Through VPN” rules are closed. The router page opens by its address. Right after the router starts, traffic may go directly for a few seconds until the service is up.',
		exclude: 'Exclude from automatic', exclude_hint: 'A regular expression for the server name, for example “[0-9]+ *GB” for servers with a traffic limit. You can still choose such a server yourself.', excluded: 'Matches: %s', excluded_none: 'No server matches.',
		log_from: 'Source', log_all: 'All', log_core: 'Xray or sing-box', log_level: 'Level', log_level_error: 'The level was not saved. Try again.', log_hint: 'Newest first, kept in memory until the router restarts. Changing the level restarts the core and drops connections for a few seconds. On info and debug the log shows visited websites.', log_save: 'Download', log_empty: 'Nothing here yet.', log_error: 'The log did not open. Reload the page.',
		no_devices: 'The router does not see any other devices yet.', 
		dns: 'DNS for direct websites', dns_provider: 'The provider', dns_crypt: 'dnscrypt-proxy2, encrypted', dns_error: 'dnscrypt-proxy2 was not installed, the provider is asked.', dns_hint: 'If dnscrypt-proxy2 is missing, it is installed automatically, 13 MB, with Quad9, Cloudflare and Google servers: when one does not answer, the others are used. The provider never sees names of websites opened through the VPN. If dnscrypt-proxy2 does not answer, the provider is asked.',
		engine: 'Core', xray_hint: 'Suits almost everyone.', sb_hint: 'The sing-box-extended build from GitHub, a separate %d MB download. Uses more memory.', sb_wait: 'Downloading sing-box. Xray is used for now.', sb_update: 'Update sing-box to %s',
		sb_errors: { no_space: 'Not enough space on the router for sing-box, Xray is used.', other: 'sing-box was not downloaded, Xray is used.' }, retry: 'Try again',
		bad: { exclude: 'The expression for automatic choice has an error. Check the brackets.', item: 'Can’t read the entry “%s”. Use a website, an address, geosite:section, geoip:section or a list name.', list_name: 'The list name “%s” is not allowed. Use lowercase Latin letters and digits, without repeats.', list_url: 'The link of the list “%s” is wrong. It starts with https://', rule: 'The rule “%s” is empty. Add websites or delete it.', many: 'Too many entries. Put them into a list and add a link to it.', via: 'The interface “%s” can’t be used.', dns: 'dnscrypt-proxy2 was not found on the router.', ports: 'Wrong ports. Use numbers from 1 to 65535, up to 16.', other: 'Could not save. Please try again.' },
		joining: 'Connecting', joining_to: 'Connecting: %s', stages: { prepare: 'Preparing the settings', start: 'Starting the core', check: 'Checking the connection' }, turning_off: 'Turning off', turn_off: 'Turn the VPN off?', turn_off_ok: 'Turn off', turn_off_text: 'Websites from “Through VPN” rules set to “Close” will not open until you turn the VPN on. Everything else will go through the provider. The internet will drop for a few seconds while switching.', off_shut: 'Websites from “Through VPN” rules are closed, everything else goes through the provider.',
		instead: '%s does not answer, %s is used for now. The router will switch back by itself.', instead_auto: '%s does not answer, automatic choice is used for now. The router will switch back by itself.', connected: 'Connected', no_link: 'No answer', in_use: 'In use now',
		rules_live: 'Your rules still apply.', rest_direct: 'Everything else that used the VPN goes directly.', rest_blocked: 'Everything else that used the VPN is closed.', rest_spare: 'Everything else that used the VPN goes through %s.',
		applying: 'Applying', applied: 'Saved and working',
		rule_fail: 'If the VPN is down', rule_fail_same: 'As in the settings: %s', rule_fail_note: 'without VPN: %s', rule_fail_hint: 'Applies when the servers do not answer. “Close” also applies while the VPN is turned off. The common option for other websites: Settings, “If the VPN is down”. With “Close”, the whole internet is closed while the core restarts, usually for a few seconds.',
		fails: { direct: 'directly', provider: 'through the provider', block: 'close' },
		keep: 'If the chosen server does not answer', keep_no: 'Use another one for now', keep_no_hint: 'The router reconnects, then switches to automatic choice or another server. It returns to the chosen server once that one answers.', keep_yes: 'Wait for this server', keep_yes_hint: 'Other servers are not used. While it is silent, the “If the VPN is down” option applies.',
		errors: {
			link: 'This does not look like a subscription link. Copy all of it, it starts with https://',
			offline: 'The subscription server is not responding. Check the internet connection and try again.',
			bad: 'There are no router settings at this link. Make sure you copied the subscription link, not a link to a single server.',
			gone: 'There is no such subscription. The link may have been changed: copy the new one.',
			expired: 'The subscription has ended. Renew it and paste the link again.',
			places: 'All device slots are taken. Free up a slot in your subscription, then try again.',
			no_hwid: 'The subscription did not accept the router. Contact your VPN support.',
			other: 'Could not connect. Please try again.'
		},
		devices: 'Devices without VPN',
		devices_hint: 'A TV, a console or a work laptop that does not get along with the VPN. Rules and ad blocking do not apply to them.',
		add_device: 'Add device',
		dev_provider: 'Regular internet with your own address.',
		dev_direct: 'This is the direct route from the settings. If it does not respond or the VPN is off, the device goes through the provider.',
		dev_direct_off: 'Right now this is the regular internet. Another connection is chosen in Settings.',
		dev_none: 'Choose at least one device.',
		mac_hint: 'If a phone changes its MAC address, turn that off in its Wi-Fi settings.',
		group_vpn: 'VPN',
		group_direct: 'Traffic without VPN',
		group_direct_hint: 'How websites that do not need the VPN are opened.',
		group_app: 'Software',
		fail_via_opt: 'Switch to another connection',
		exclude_label: 'Server name',
		dns_provider_hint: 'Works right away. The provider sees the names of direct websites.',
		via_auto_hint: 'Through the provider.'
	}
};

// Подписка действует
const LIVE = [ 'on', 'off', 'starting', 'direct', 'no_internet' ];

// Язык из настроек роутера. Стоит «авто» или русского пакета LuCI нет: язык браузера
let lang, T;
function setLang(router) {
	const page = document.documentElement.lang;
	lang = /^ru/i.test(router && router != 'auto' ? router : page && page != 'en' ? page : navigator.language) ? 'ru' : 'en';
	T = TEXT[lang];
}

const LINKED = [ ...LIVE, 'expired', 'places', 'no_hwid', 'gone' ];

const CSS = `
.roof { --v:#6552ad; --v-text:#54439b; --ok:#137544; --warn:#905a0a; --err:#b7393d; --line:color-mix(in srgb,currentColor 14%,transparent); --edge:color-mix(in srgb,currentColor 42%,transparent);
	--fill:color-mix(in srgb,currentColor 5%,transparent); --dim:color-mix(in srgb,currentColor 68%,transparent); max-width:1160px; font-size:14px; line-height:20px; }
.roof.dark { --v:#7362b4; --v-text:#b5abd9; --ok:#34c77b; --warn:#e0a23c; --err:#f0606a; }
.roof *, .roof *::before, .roof *::after { box-sizing:border-box; }
.roof h2, .roof h3, .roof h4, .roof p, .roof dl, .roof dd, .roof ul { margin:0; padding:0; border:0; background:none; }
.roof h3 { font-size:16px; line-height:24px; font-weight:600; }
.roof h4 { font-size:13px; line-height:18px; font-weight:600; }
.roof .dim { color:var(--dim); }
.roof .num { font-variant-numeric:tabular-nums; }

.roof input, .roof select, .roof textarea { box-shadow:none !important; }
.roof button { font:inherit; color:inherit; cursor:pointer; margin:0; box-shadow:none !important; text-shadow:none; }
.roof .btn2 { min-height:36px; padding:7px 12px; border:1px solid var(--line); border-radius:8px; background:none; font-weight:600; white-space:nowrap; box-shadow:none; text-shadow:none; }
.roof .btn2 .spin { margin-right:8px; }
.roof .btn2:hover:not(:disabled) { border-color:var(--v); }
.roof .btn2.main { background:var(--v); border-color:var(--v); color:#fff; }
.roof .btn2.bad { color:var(--err); }
.roof button:disabled { opacity:.6; cursor:default; }
.roof button:focus-visible, .roof input:focus-visible, .roof select:focus-visible, .roof textarea:focus-visible { outline:2px solid var(--v-text); outline-offset:2px; }
.roof .lnk { border:0; background:none; padding:8px; min-height:36px; border-radius:8px; color:var(--v-text); font-weight:600; font-size:13px; }
.roof .lnk:hover:not(:disabled) { text-decoration:underline; } .roof .lnk.bad { color:var(--err); }

.roof .cap { display:flex; flex-wrap:wrap; align-items:flex-end; gap:0 24px; margin-bottom:16px; border-bottom:1px solid var(--line); }
.roof .cap h2 { font-size:22px; line-height:28px; padding:8px 0; }
.roof .roof-tabs { display:flex; gap:4px; overflow-x:auto; }
.roof .roof-tabs button { flex:none; border:0; border-bottom:3px solid transparent; background:none; padding:9px 12px 8px; min-height:44px; font-weight:600; color:var(--dim); }
.roof .roof-tabs button:hover { color:inherit; } .roof .roof-tabs button[aria-selected=true] { color:inherit; border-bottom-color:var(--v) !important; }
.roof .roof-tabs button:focus-visible { outline-offset:-2px; }

.roof .hero { display:flex; flex-wrap:wrap; align-items:center; gap:10px 32px; padding:12px 16px; border-radius:12px; background:var(--fill); }
.roof .hero.on { background:color-mix(in srgb,var(--v) 13%,transparent); }
.roof .hero.warn { background:color-mix(in srgb,var(--warn) 15%,transparent); }
.roof .hero .say { flex:1 1 280px; min-width:0; }
.roof .word { font-size:20px; line-height:26px; font-weight:700; }
.roof .lamp { flex:none; display:grid; place-items:center; width:44px; height:44px; margin-right:-16px; border-radius:50%; background:color-mix(in srgb,currentColor 10%,transparent); color:var(--dim); }
.roof .lamp svg { width:24px; height:24px; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
.roof .hero.on .lamp { background:var(--v); color:#fff; } .roof .hero.warn .lamp { background:color-mix(in srgb,var(--warn) 22%,transparent); color:var(--warn); } .roof .hero.join .lamp { background:none; color:var(--v-text); }
.roof .spin { display:inline-block; flex:none; width:1em; height:1em; border:2px solid color-mix(in srgb,currentColor 25%,transparent); border-top-color:currentColor; border-radius:50%; vertical-align:-.12em; animation:roof-spin .8s linear infinite; }
.roof .lamp .spin { width:36px; height:36px; border-width:3px; }
@keyframes roof-spin { to { transform:rotate(1turn); } }
.roof .steps { flex:1 0 100%; display:grid; grid-template-columns:repeat(3,1fr); gap:8px; margin:0; padding:0; list-style:none; font-size:13px; line-height:18px; color:var(--dim); }
.roof .steps li { margin:0; padding-top:8px; border-top:3px solid color-mix(in srgb,currentColor 25%,transparent); }
.roof .steps .done { border-color:var(--v); } .roof .steps .now { border-color:var(--v); color:inherit; font-weight:600; animation:roof-pulse 1.4s ease-in-out infinite; }
@keyframes roof-pulse { 50% { border-color:color-mix(in srgb,var(--v) 30%,transparent); } }
.roof .hero p { max-width:62ch; }
.roof .switch { flex:none; position:relative; width:60px; height:36px; border:0; border-radius:18px; padding:0; background:color-mix(in srgb,currentColor 28%,transparent); transition:background .15s; }
.roof .switch::after { content:''; position:absolute; top:4px; left:4px; width:28px; height:28px; border-radius:50%; background:#fff; transition:transform .15s; }
.roof .switch[aria-checked=true] { background:var(--v); } .roof .switch:disabled { opacity:1; cursor:progress; }
.roof .switch[aria-busy=true]::before { content:''; position:absolute; z-index:1; top:10px; left:10px; width:16px; height:16px; border:2px solid #0003; border-top-color:#444; border-radius:50%; animation:roof-spin .8s linear infinite; } .roof .switch[aria-busy=true][aria-checked=true]::before { left:34px; }
.roof .switch[aria-checked=true]::after { transform:translateX(24px); }
.roof .facts { display:flex; flex-wrap:wrap; gap:6px 24px; }
.roof .facts dt { color:var(--dim); font-weight:400; font-size:12px; line-height:16px; }
.roof .facts dd { font-weight:600; }

.roof .part { margin-top:24px; } .roof .part.first { margin-top:0; }
.roof .head { display:flex; flex-wrap:wrap; justify-content:space-between; align-items:center; gap:4px 16px; min-height:36px; margin-bottom:6px; }
.roof .hint, .roof .note { font-size:13px; line-height:18px; color:var(--dim); max-width:72ch; } .roof .note.err { color:var(--err); }
.roof .row { display:flex; flex-wrap:wrap; align-items:center; gap:8px; }
.roof .error { margin:8px 0; padding:8px 12px; border-radius:8px; background:color-mix(in srgb,var(--err) 14%,transparent); }

.roof .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(min(100%,210px),1fr)); gap:8px; margin-top:8px; }
.roof .grid.full { grid-template-columns:repeat(auto-fill,minmax(min(100%,300px),1fr)); }
.roof .srv { position:relative; display:flex; align-items:center; gap:0 8px; min-height:48px; padding:4px 4px 4px 12px; border-radius:10px; background:var(--fill); box-shadow:inset 0 0 0 1px transparent; transition:box-shadow .1s; }
.roof .srv:hover { box-shadow:inset 0 0 0 1px var(--v); }
.roof .srv.sel { background:color-mix(in srgb,var(--v) 14%,transparent); box-shadow:inset 0 0 0 2px var(--v); }
.roof .srv.auto { padding:8px 12px; }
.roof .land { display:grid; grid-template-columns:136px minmax(0,1fr); gap:0 12px; margin-top:12px; } .roof .land .grid { margin-top:0; }
.roof .land h4 { display:flex; align-items:center; gap:10px; min-height:46px; margin:0; font-size:14px; line-height:18px; font-weight:600; }
.roof .flag { flex:none; width:24px; height:16px; border-radius:3px; background:center/cover; box-shadow:0 0 0 1px color-mix(in srgb,currentColor 18%,transparent); }
.roof .bolt { flex:none; width:24px; height:16px; background:var(--v-text); -webkit-mask:var(--bolt) center/16px no-repeat; mask:var(--bolt) center/16px no-repeat; --bolt:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath d='M9.500 0L2.500 9h4.300L6 16l7.500-9.500H9z'/%3E%3C/svg%3E"); }
.roof .srv.auto.sel .who::after { content:''; flex:none; margin-left:auto; width:18px; height:18px; border-radius:50%; background:var(--v) url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 18 18' fill='none' stroke='%23fff' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M5 9.300l2.700 2.700L13 6.500'/%3E%3C/svg%3E"); }
.roof .srv .who { flex:1; display:flex; align-items:center; gap:0 8px; min-width:0; } .roof .srv.auto .who { flex-wrap:wrap; }
.roof .iso { flex:none; min-width:28px; padding:0 5px; border-radius:5px; background:color-mix(in srgb,currentColor 11%,transparent); text-align:center; font-size:11px; line-height:18px; font-weight:700; }
.roof .srv .live { flex-basis:auto; display:flex; align-items:center; gap:6px; font-size:12px; line-height:16px; font-weight:600; color:var(--v-text); } .roof .srv .live.bad { color:var(--warn); }
.roof .srv .name { display:flex; flex-wrap:wrap; align-items:center; gap:2px 8px; min-width:0; } .roof .srv .pick { overflow-wrap:break-word; }
.roof .pick { box-shadow:none !important; border:0; background:none; padding:0; text-align:left; font-weight:600; min-width:0; overflow-wrap:anywhere; }
.roof .pick::after { content:''; position:absolute; inset:0; border-radius:10px; }
.roof .pick:focus-visible { outline:0; } .roof .pick:focus-visible::after { outline:2px solid var(--v-text); outline-offset:-2px; }
.roof .kind { font-size:12px; line-height:16px; color:var(--dim); } .roof .kind b { color:var(--v-text); }
.roof .kind.g, .roof .kind.p, .roof .kind.b { --k:var(--ok); padding:1px 7px; border-radius:5px; background:color-mix(in srgb,var(--k) 20%,transparent); color:inherit; } .roof .kind.p { --k:#d6409f; } .roof .kind.b { --k:#3b82c4; }
.roof .sig { display:flex; align-items:center; gap:6px; white-space:nowrap; }
.roof .bars { flex:none; display:flex; align-items:flex-end; gap:2px; height:12px; }
.roof .bars i { width:3px; border-radius:1px; background:color-mix(in srgb,currentColor 22%,transparent); }
.roof .bars i:nth-child(1) { height:4px; } .roof .bars i:nth-child(2) { height:7px; } .roof .bars i:nth-child(3) { height:9px; } .roof .bars i:nth-child(4) { height:12px; }
.roof .bars.ok i.f { background:var(--ok); } .roof .bars.warn i.f { background:var(--warn); } .roof .bars.err i.f { background:var(--err); }
.roof .srv .spd { position:relative; z-index:1; flex:none; display:flex; align-items:center; justify-content:flex-end; gap:6px; min-width:84px; min-height:40px; padding:0 8px; border:0; border-radius:8px; background:none; font-size:13px; font-weight:600; white-space:nowrap; }
.roof .srv .spd:hover:not(:disabled) { background:color-mix(in srgb,var(--v) 18%,transparent); } .roof .srv .spd:disabled { opacity:1; } .roof .srv .spd.ask { color:var(--v-text); }

.roof .meters { display:grid; grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr)); gap:0 32px; }
.roof .meter { display:grid; grid-template-columns:84px 1fr 100px; align-items:center; gap:12px; min-height:30px; }
.roof .meter .track { height:8px; border-radius:4px; background:var(--fill); overflow:hidden; }
.roof .meter .track i { display:block; height:100%; border-radius:4px; background:color-mix(in srgb,currentColor 45%,transparent); transition:width .25s; }
.roof .meter.vpn .track i { background:var(--v); }
.roof .meter.wait .track i { width:35% !important; transition:none; animation:roof-run 1.2s ease-in-out infinite; } @keyframes roof-run { from { transform:translateX(-100%); } to { transform:translateX(290%); } }
.roof .meter .num { text-align:right; font-weight:600; white-space:nowrap; }

.roof .link { max-width:640px; margin-bottom:12px; } .roof .link label { display:block; font-weight:600; margin-bottom:6px; } .roof .link .hint { margin-top:6px; }
.roof .link input, .roof .site-add input, .roof .field input, .roof .field select, .roof .field textarea { height:36px; margin:0; padding:0 10px; border:1px solid var(--edge); border-radius:8px; background:transparent; color:inherit; font:inherit; font-weight:400; box-shadow:none; }
.roof .link input, .roof .site-add input { flex:1 1 220px; width:auto; min-width:0; max-width:420px; }
.roof .buy { display:flex; align-items:center; gap:10px; margin:12px 0 0; }

.roof .shelf { margin-top:16px; border:1px solid var(--line); border-radius:12px; overflow:hidden; } .roof .conf > .shelf:first-child { margin-top:0; } .roof .shelf .hint { max-width:110ch; }
.roof .shelf > .head { margin:0; padding:12px 16px; } .roof .shelf > .head > div:first-child { flex:1 1 320px; min-width:0; }
.roof .shelf > .pad { padding:0 16px 12px; } .roof .shelf > .note { padding:0 16px 12px; }
.roof .item { position:relative; border-top:1px solid var(--line); }
.roof .item .line { position:relative; display:grid; grid-template-columns:minmax(0,5fr) minmax(0,6fr); align-items:center; gap:2px 16px; min-height:48px; padding:6px 40px 6px 16px; }
.roof .item .line:not(.still):hover { background:var(--fill); }
.roof .item .text { min-width:0; overflow-wrap:anywhere; } .roof .item .text > .dim { display:block; font-size:13px; line-height:18px; }
.roof .item .val { display:flex; flex-wrap:wrap; align-items:center; gap:0 12px; min-width:0; overflow-wrap:anywhere; } .roof .item .val .lnk { margin-left:auto; } .roof .item .val > b { font-weight:400; } .roof .item .val.vpn > b, .roof .item .val.block > b { font-weight:600; }
.roof .val.vpn > b { color:var(--v-text); } .roof .val.block > b { color:var(--err); }
.roof .item .lnk { position:relative; z-index:1; }
.roof .item.off .text, .roof .item.off .val > b { opacity:.6; }
.roof .item > .note, .roof .item > .row { padding:0 16px 10px; margin-top:-2px; }
.roof .chev { position:absolute; right:10px; top:calc(50% - 5px); pointer-events:none; width:8px; height:8px; margin:0 8px; border:solid var(--dim); border-width:0 2px 2px 0; transform:rotate(-45deg); }
.roof .field { display:block; margin:0; font-weight:600; font-size:13px; min-width:0; }
.roof .field input, .roof .field select, .roof .field textarea { display:block; width:100%; max-width:none; min-width:0; margin-top:4px; }
.roof .field textarea { height:auto; min-height:110px; padding:8px 10px; resize:vertical; }
.roof .field select option { color:#222; background:#fff; }
.roof .tick { display:flex; gap:10px; align-items:center; font-weight:600; margin:0; width:auto; min-height:36px; cursor:pointer; }
.roof .tick input { flex:none; margin:0; width:16px; height:16px; accent-color:var(--v); }
.roof .opts { display:grid; gap:8px; } .roof .opt { position:relative; display:flex; gap:10px; margin:0; padding:10px 12px; border:1px solid var(--line); border-radius:10px; cursor:pointer; } .roof .opt:hover { border-color:var(--v); }
.roof .opt:has(input[type=radio]:checked) { border-color:var(--v); background:color-mix(in srgb,var(--v) 10%,transparent); } .roof .opt input[type=radio] { flex:none; width:16px; height:16px; margin:2px 0 0; accent-color:var(--v); }
.roof .opt > span { flex:1; min-width:0; } .roof .opt b, .roof .opt .hint { display:block; } .roof .opt .hint { font-weight:400; } .roof .opt select { margin-top:8px; } .roof .opt .lnk { margin:-8px -8px -8px 0; }
.roof.dlg { max-width:none; display:grid; gap:12px; text-align:left; } .roof.dlg .ends { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:8px 16px; margin-top:4px; } .roof.dlg .ends .row { margin-left:auto; }
.roof .sets { display:flex; flex-wrap:wrap; gap:6px; margin-top:6px; } .roof .set { min-height:32px; padding:0 12px; border:1px solid var(--edge); border-radius:16px; background:none; font-size:13px; font-weight:400; } .roof .set:hover { border-color:var(--v); }
.roof .set[aria-pressed=true] { border-color:var(--v); background:var(--v); color:#fff; }
.roof.dlg .two { display:grid; grid-template-columns:1fr 1fr; gap:12px; } .roof.dlg .pickers { max-height:50vh; overflow:auto; }
.roof .logbar { display:flex; flex-wrap:wrap; align-items:flex-end; gap:8px 12px; margin:12px 0; } .roof .logbar .btn2 { margin-left:auto; } .roof .logbar select { width:auto; min-width:150px; }
.roof .logs { margin-top:10px; border:1px solid var(--line); border-radius:8px; padding:8px 12px; font:12px/1.6 ui-monospace,Menlo,Consolas,monospace; max-height:70vh; overflow:auto; }
.roof .logs > div { display:grid; grid-template-columns:150px 76px minmax(0,1fr); gap:0 12px; overflow-wrap:anywhere; } .roof .logs .error { color:var(--err); } .roof .logs .warning { color:var(--warn); }

.roof .bar { display:flex; flex-wrap:wrap; align-items:center; gap:8px 12px; margin-top:16px; padding:8px 12px; border-radius:10px; border:1px solid var(--line); background:#fff; } .roof.dark .bar { background:#262626; }
.roof .site { display:grid; position:relative; grid-template-columns:minmax(0,5fr) minmax(0,6fr); align-items:center; gap:0 16px; min-height:44px; padding:4px 40px 4px 16px; border-top:1px solid var(--line); overflow-wrap:anywhere; } .roof .site .host { font-weight:600; }
.roof .site .way { display:flex; flex-wrap:wrap; gap:0 8px; } .roof .site .r-vpn { color:var(--v-text); } .roof .site .r-block { color:var(--err); }
.roof .site .x { position:absolute; right:2px; top:calc(50% - 18px); } .roof .x { flex:none; width:36px; height:36px; padding:0; border:0; border-radius:8px; background:none; color:var(--dim); font-size:20px; line-height:1; }
.roof .x:hover { color:inherit; background:var(--line); }
@media (max-width:760px) {
	.roof .land { grid-template-columns:1fr; } .roof .land h4 { min-height:32px; } .roof .srv.auto { padding-right:40px; } .roof .srv.auto.sel .who::after { position:absolute; right:12px; top:12px; }
	.roof .item .line { grid-template-columns:minmax(0,1fr); } .roof .site { grid-template-columns:minmax(0,1fr); }
	.roof.dlg .two { grid-template-columns:1fr; } .roof .logs > div { grid-template-columns:auto 1fr; padding:4px 0; } .roof .logs .msg { grid-column:1/-1; } .roof .logbar .btn2 { margin-left:0; }
	.roof .hero { position:relative; } .roof .hero .say { flex-basis:60%; padding-right:72px; } .roof .switch { position:absolute; top:12px; right:12px; }
	.roof .link input, .roof .site-add input, .roof .field input, .roof .field select, .roof .field textarea { font-size:16px; }
}
@media (prefers-reduced-motion:reduce) { .roof * { transition:none !important; } .roof *, .roof *::before { animation-duration:3s !important; } .roof .meter.wait .track i { animation:none !important; width:100% !important; opacity:.4; } }
`;

const flat = (list) => list.flat(Infinity).filter((c) => c != null && c !== '' && c !== false);

// Дети всегда списком: одну строку LuCI вставляет как HTML, а имена приходят из подписки
function h(tag, attrs, ...children) {
	return E(tag, Object.fromEntries(Object.entries(attrs ?? {}).filter(([ , v ]) => v != null)), flat(children));
}

const flagOf = (name) => name.match(/\p{Regional_Indicator}{2}/u)?.[0];
const isoOf = (flag) => [ ...flag ].map((c) => String.fromCharCode(c.codePointAt(0) - 0x1f1e6 + 65)).join('');

// Имена у всех VPN свои, показываем как есть
function parseName(name) {
	const flag = flagOf(name), title = name.replace(/\p{Regional_Indicator}/gu, ' ').replace(/\s+/g, ' ').trim();
	return { iso: flag ? isoOf(flag) : null, title: title || (flag ? isoOf(flag) : name) };
}

// Флаги рисуем сами: в Windows их нет в шрифтах. h и v: полосы, x: крест на поле, иначе разметка на поле 60×40.
// Мелкие гербы опущены. Если флага здесь нет, показываем код страны
const star = (x, y, r, c) => `<path fill='#${c}' d='M${Array.from({ length: 10 }, (_, i) => { const a = Math.PI * (i / 5 - .5), q = i % 2 ? r * .4 : r; return (x + q * Math.cos(a)).toFixed(1) + ' ' + (y + q * Math.sin(a)).toFixed(1); }).join('L')}z'/>`;
const box = (x, y, w, h, c) => `<path fill='#${c}' d='M${x} ${y}h${w}v${h}h-${w}z'/>`, dot = (x, y, r, c) => `<circle cx='${x}' cy='${y}' r='${r}' fill='#${c}'/>`;
const moon = (x, y, r, c, bg, dx = r / 4) => dot(x, y, r, c) + dot(x + dx, y, r * .8, bg);
const FLAGS = {
	AE: () => bands('h', '00732f fff 000') + box(0, 0, 15, 40, 'f00'), AM: 'h d90012 0033a0 f2a800', AR: () => bands('h', '74acdf fff 74acdf') + dot(30, 20, 4, 'f6b40e'),
	AT: 'h ed2939 fff ed2939', AZ: () => bands('h', '0092bc e4002b 00af66') + moon(28, 20, 5, 'fff', 'e4002b') + star(34, 20, 3, 'fff'), BE: 'v 000 fae042 ed2939', BG: 'h fff 00966e d62612',
	BR: () => box(0, 0, 60, 40, '009b3a') + `<path fill='#fedf00' d='M30 5l24 15-24 15L6 20z'/>` + dot(30, 20, 8, '002776'), CA: () => box(0, 0, 60, 40, 'fff') + box(0, 0, 15, 40, 'd80621') + box(45, 0, 15, 40, 'd80621') + `<path fill='#d80621' d='M30 8l3 5 3-1-1 7 4-3 1 3 3 0-2 5-7 4h-3v5h-2v-5h-3l-7-4-2-5 3 0 1-3 4 3-1-7 3 1z'/>`,
	CH: () => box(0, 0, 60, 40, 'da291c') + box(26, 8, 8, 24, 'fff') + box(18, 16, 24, 8, 'fff'), CL: () => bands('h', 'fff d52b1e') + box(0, 0, 20, 20, '0039a6') + star(10, 10, 6, 'fff'),
	CN: () => box(0, 0, 60, 40, 'de2910') + star(12, 12, 7, 'ffde00') + [ [ 23, 5 ], [ 27, 10 ], [ 27, 16 ], [ 23, 21 ] ].map(([ x, y ]) => star(x, y, 2.4, 'ffde00')).join(''), CO: 'h fcd116 fcd116 003893 ce1126',
	CZ: () => bands('h', 'fff d7141a') + `<path fill='#11457e' d='M0 0l30 20L0 40z'/>`, DE: 'h 000 d00 ffce00', DK: 'x c8102e fff', EE: 'h 0072ce 000 fff', ES: 'h aa151b f1bf00 f1bf00 aa151b',
	EU: () => box(0, 0, 60, 40, '039') + Array.from({ length: 12 }, (_, i) => star(30 + 12 * Math.sin(i * Math.PI / 6), 20 - 12 * Math.cos(i * Math.PI / 6), 2.6, 'fc0')).join(''),
	FI: 'x fff 003580', FR: 'v 0055a4 fff ef4135',
	GB: () => box(0, 0, 60, 40, '012169') + `<path stroke='#fff' stroke-width='8' d='M0 0l60 40M60 0L0 40'/><path stroke='#c8102e' stroke-width='3' d='M0 0l60 40M60 0L0 40'/><path stroke='#fff' stroke-width='13' d='M30 0v40M0 20h60'/><path stroke='#c8102e' stroke-width='8' d='M30 0v40M0 20h60'/>`,
	GE: () => box(0, 0, 60, 40, 'fff') + box(26, 0, 8, 40, 'f00') + box(0, 16, 60, 8, 'f00') + [ [ 13, 8 ], [ 47, 8 ], [ 13, 32 ], [ 47, 32 ] ].map(([ x, y ]) => box(x - 1, y - 4, 2, 8, 'f00') + box(x - 4, y - 1, 8, 2, 'f00')).join(''),
	GR: () => bands('h', '0d5eaf fff 0d5eaf fff 0d5eaf fff 0d5eaf fff 0d5eaf') + box(0, 0, 22, 22.2, '0d5eaf') + box(9, 0, 4.4, 22.2, 'fff') + box(0, 9, 22, 4.4, 'fff'), HU: 'h ce2939 fff 477050', ID: 'h ce1126 fff', IE: 'v 169b62 fff ff883e',
	IL: () => box(0, 0, 60, 40, 'fff') + box(0, 5, 60, 6, '0038b8') + box(0, 29, 60, 6, '0038b8') + `<path fill='none' stroke='#0038b8' stroke-width='1.4' d='M30 13.500l5.600 9.700H24.400zM30 26.500l5.600-9.700H24.400z'/>`,
	IN: () => bands('h', 'f93 fff 138808') + `<circle cx='30' cy='20' r='5' fill='none' stroke='#000080' stroke-width='1.500'/>` + dot(30, 20, 1.2, '000080'), IS: 'x 02529c fff dc1e35', IT: 'v 009246 fff ce2b37', JP: () => box(0, 0, 60, 40, 'fff') + dot(30, 20, 11, 'bc002d'),
	LT: 'h fdb913 006a44 c1272d', LU: 'h ed2939 fff 00a1de', LV: 'h 9e3039 9e3039 fff 9e3039 9e3039', MC: 'h ce1126 fff', NG: 'v 008751 fff 008751', NL: 'h ae1c28 fff 21468b', NO: 'x ba0c2f fff 00205b', PE: 'v d91023 fff d91023', PL: 'h fff dc143c',
	PT: () => box(0, 0, 60, 40, 'f00') + box(0, 0, 24, 40, '060') + dot(24, 20, 7, 'ff0') + dot(24, 20, 4, 'f00'), RO: 'v 002b7f fcd116 ce1126', RU: 'h fff 0039a6 d52b1e', SE: 'x 006aa7 fecc00',
	SG: () => bands('h', 'ed2939 fff') + moon(12, 10, 7, 'fff', 'ed2939', 3) + [ [ 20, 5 ], [ 24, 8.5 ], [ 22.5, 14 ], [ 17.5, 14 ], [ 16, 8.5 ] ].map(([ x, y ]) => star(x, y, 1.7, 'fff')).join(''),
	TH: 'h a51931 f4f5f8 2d2a4a 2d2a4a f4f5f8 a51931', TR: () => box(0, 0, 60, 40, 'e30a17') + moon(22, 20, 10, 'fff', 'e30a17') + star(36, 20, 5, 'fff'), TW: () => box(0, 0, 60, 40, 'fe0000') + box(0, 0, 30, 20, '000095') + dot(15, 10, 6, 'fff'), UA: 'h 0057b7 ffd700',
	US: () => bands('h', 'b22234 fff b22234 fff b22234 fff b22234 fff b22234 fff b22234 fff b22234') + box(0, 0, 25, 21.5, '3c3b6e') + [ 3, 8, 13, 18 ].map((y, i) => [ 3, 8, 13, 18, 22 ].map((x) => dot(x, y, 1, 'fff')).join('')).join(''),
	VN: () => box(0, 0, 60, 40, 'da251d') + star(30, 20, 11, 'ff0'), ZA: () => bands('h', 'e03c31 001489') + `<path stroke='#fff' stroke-width='14' fill='none' d='M0 0l26 20L0 40M26 20h34'/><path fill='#000' d='M0 6l18 14L0 34z'/><path stroke='#007749' stroke-width='8' fill='none' d='M0 0l26 20L0 40M26 20h34'/>`
};

function bands(way, list) {
	const c = list.split(' '), n = c.length;
	if (way == 'x')
		return box(0, 0, 60, 40, c[0]) + box(16, 0, 10, 40, c[1]) + box(0, 15, 60, 10, c[1]) + (c[2] ? box(18.5, 0, 5, 40, c[2]) + box(0, 17.5, 60, 5, c[2]) : '');
	return c.map((x, i) => way == 'v' ? box(60 / n * i, 0, 60 / n + .2, 40, x) : box(0, 40 / n * i, 60, 40 / n + .2, x)).join('');
}

// «Germany», «Germany HY2», «Germany Reality» под заголовком страны: «Germany», «HY2», «Reality»
function shortNames(items) {
	const words = items.map((x) => parseName(x.name).title.split(' '));
	let n = 0;
	while (words.length > 1 && words.every((w) => n < w.length && w[n] == words[0][n]))
		n++;
	// Имя без окончания остаётся целым, поэтому сравниваем и с самым коротким
	const base = words.reduce((a, b) => a.length <= b.length ? a : b);
	return words.map((w) => w.slice(Math.min(n, base.length)).join(' ') || w.join(' '));
}

const KINDS = { Reality: 'g', TLS: 'g', Hysteria2: 'p', XHTTP: 'b' };

const drawn = {};
function flagUrl(iso) {
	const f = FLAGS[iso];
	if (!f)
		return null;
	return drawn[iso] ??= `url("data:image/svg+xml,${encodeURIComponent(`<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 60 40'>${typeof f == 'string' ? bands(f[0], f.slice(2)) : f()}</svg>`)}")`;
}

const flagIcon = (iso) => !iso ? null : flagUrl(iso) ? h('span', { 'class': 'flag', 'aria-hidden': 'true', 'style': 'background-image:' + flagUrl(iso) }) : h('span', { 'class': 'iso', 'aria-hidden': 'true' }, iso);

function countryName(iso) {
	try { return new Intl.DisplayNames([ lang ], { type: 'region' }).of(iso); } catch (e) { return iso; }
}

const two = (n, size) => String(n).padStart(size ?? 2, '0');
const stamp = (at) => { const d = new Date(at); return `${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}:${two(d.getSeconds())}.${two(d.getMilliseconds(), 3)}`; };

const shop = (text) => h('p', { 'class': 'buy' }, h('img', { 'src': L.resource('view/aproxy-roof/aproxy.png'), 'width': 32, 'height': 32, 'alt': '' }),
	h('span', {}, text, ' ', h('a', { 'href': 'https://aproxy.net', 'target': '_blank', 'rel': 'noopener noreferrer' }, 'aproxy.net')));

function signal(ms) {
	const n = ms == 0 ? 1 : ms < 200 ? 4 : ms < 400 ? 3 : ms < 900 ? 2 : 1;
	return h('span', { 'class': 'sig num' },
		h('span', { 'class': 'bars ' + (n > 2 ? 'ok' : n == 2 ? 'warn' : 'err'), 'aria-hidden': 'true' }, [ 1, 2, 3, 4 ].map((i) => h('i', { 'class': i <= n ? 'f' : '' }))),
		ms == 0 ? T.no_answer : T.ms.format(ms));
}

const spin = () => h('span', { 'class': 'spin', 'aria-hidden': 'true' });
const ICONS = { on: '<path d="M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z"/><path d="M9 12l2.200 2.200L15.200 10"/>', warn: '<path d="M12 4l9 16H3z"/><path d="M12 10v4M12 17v.010"/>', off: '<path d="M12 4v8"/><path d="M7 7a7 7 0 1 0 10 0"/>' };
function icon(name) {
	const box = h('span', {});
	box.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true">${ICONS[name]}</svg>`;   // только свои рисунки
	return box.firstChild;
}
const mbit = (bps) => T.mbit.format((bps / 1e6).toLocaleString(lang, { maximumFractionDigits: bps < 1e7 ? 1 : 0 }));
const day = (v) => new Date(v).toLocaleDateString(lang, { day: 'numeric', month: 'long', year: 'numeric' });
const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));

// Готовые наборы для окна правила: [ название, что делать, записи ]. Название: ключ T.sets или само имя
const SETS = [
	[ 'YouTube', 'vpn', 'geosite:youtube' ],
	[ 'Telegram', 'vpn', 'geosite:telegram', 'geoip:telegram' ],
	// Звонки идут по адресам, без имени сайта
	[ 'Discord', 'vpn', 'geosite:discord', '66.22.192.0/18', '138.128.136.0/21', '5.200.14.128/25' ],
	[ 'TikTok', 'vpn', 'geosite:tiktok' ],
	[ 'Instagram, WhatsApp', 'vpn', 'geosite:meta', 'geoip:facebook' ],
	[ 'X (Twitter)', 'vpn', 'geosite:twitter', 'geoip:twitter' ],
	[ 'ai', 'vpn', 'geosite:category-ai-!cn' ],
	[ 'Netflix', 'vpn', 'geosite:netflix', 'geoip:netflix' ],
	[ 'Spotify', 'vpn', 'geosite:spotify' ],
	[ 'Signal', 'vpn', 'geosite:signal' ],
	[ 'CurseForge', 'vpn', 'geosite:curseforge', 'overwolf.com' ],
	[ 'Roblox', 'vpn', 'geosite:roblox', '128.116.0.0/17', '209.206.40.0/21' ],
	[ 'blocked', 'vpn', 'geosite:blocked-in-ru' ],
	[ 'gov', 'provider', 'geosite:category-gov-ru', 'max.ru', 'oneme.ru', 'okcdn.ru' ],
	[ 'banks', 'provider', 'geosite:category-bank-ru' ],
	[ 'ru', 'provider', 'geosite:category-ru', 'geoip:ru' ],
	[ 'ads', 'block', 'geosite:category-ads-all' ]
];
const NEW = { rule: () => ({ name: '', action: 'vpn', enabled: true, items: [] }), list: () => ({ name: '', url: '' }) };
const when = (sec) => new Date(sec * 1000).toLocaleString(lang, { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' });

// Из адреса страницы берём сайт, русские имена переводим в punycode
function cleanItem(s) {
	s = s.trim();
	const m = s.match(/^((?:domain|full):)?(.*)$/i), pre = m[1] ?? '';
	if (/^https?:\/\//i.test(m[2]) || /[^\x00-\x7f]/.test(m[2]))
		try { return pre + new URL(/^https?:/i.test(m[2]) ? m[2] : 'http://' + m[2].replace(/^\*?\./, '')).hostname.replace(/^www\./, ''); } catch (e) {}
	return s;
}

return view.extend({
	handleSave: null,
	handleSaveApply: null,
	handleReset: null,

	load() {
		return Promise.all([ L.resolveDefault(call.status(), null), L.resolveDefault(call.servers(), null), L.resolveDefault(call.settings(), null) ]);
	},

	// Пока роутер переключается, спрашиваем чаще обычного
	follow(s) {
		const go = s?.linked && s.enabled && (s.stage || s.switching || s.state == 'starting');
		if (go && !this.following)
			this.following = wait(1000).then(() => { this.following = null; return this.refresh(); });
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
		return call.status().then((s) => { this.misses = 0; return s; }, () => {
			// Один пропуск бывает и при перезапуске сети роутера
			this.misses = (this.misses ?? 0) + 1;
			return this.misses > 1 ? { state: 'lost' } : undefined;
		}).then((s) => {
			if (s === undefined)
				return;
			const stale = s?.linked && (s.revision != this.revision || s.testing != !!this.data?.testing || (s.server ?? null) != (this.data?.selected ?? null));
			return (stale ? L.resolveDefault(call.servers(), null) : Promise.resolve(null)).then((d) => {
				if (d) {
					this.data = d;
					this.revision = s.revision;
				}
				// Правки пользователя не затираем
				if (s?.version && (!this.dirty && (s.loading || this.loading) || !this.conf))
					return this.reloadSettings().then(() => { this.loading = s.loading; if (this.edit && this.tabBox.style.display) this.show(this.tab); this.draw(s); });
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
		// LuCI на время ответа добавляет классу «spinning» свою картинку, у нас своя
		return h('button', { 'type': 'button', 'class': 'btn2 ' + style, 'click': (ev) => {
			const b = ev.currentTarget, wheel = spin(), done = () => { wheel.remove(); b.disabled = false; b.removeAttribute('aria-busy'); };
			const r = fn.call(this, ev);
			if (!r?.then)
				return;
			b.disabled = true;
			b.setAttribute('aria-busy', 'true');
			if (!b.querySelector('.spin'))
				b.prepend(wheel);
			return r.then(done, done);
		}, ...(attrs ?? {}) }, text);
	},

	// Что сказать под заголовком
	story(s, state) {
		const name = s?.server != null ? parseName(s.server).title : null;
		if (state == 'on' && s.current != null)
			return s.current ? T.instead.format(name ?? T.auto, parseName(s.current).title) : T.instead_auto.format(name ?? T.auto);
		if (state == 'off' && s.shut && !(s.blocked && s.error))
			return T.off_shut;
		if (s?.rules)
			return T.rules_live + ' ' + (s.blocked ? T.rest_blocked : s.spare ? T.rest_spare.format(s.spare) : T.rest_direct);
		if (s?.blocked)
			return T.blocked;
		if (s?.spare)
			return T.spare.format(s.spare);
		if (state == 'direct' && s.error == 'config' && s.engine == 'sing-box')
			return T.direct_engine;
		return name && state == 'on' ? T.on_manual : name && state == 'direct' ? T.direct_manual : T[state][1];
	},

	hero(s, state) {
		const manual = s?.server != null, parts = manual ? parseName(s.server) : null, joining = this.joining(s, state), live = s?.linked && LIVE.includes(state);
		const facts = [];
		const fact = (k, v) => facts.push(h('div', {}, h('dt', {}, k), h('dd', { 'class': 'num' }, v)));
		if (live && !joining) {
			if (s.enabled)
				fact(T.server, state == 'on' && s.current != null ? s.current ? parseName(s.current).title : T.auto : manual ? parts.title : T.auto);
			if (s.delay != null)
				fact(T.delay, T.ms.format(s.delay));
			if (s.via && s.enabled && state == 'on')
				fact(T.via_fact, s.via_ok ? s.via : T.via_lost.format(s.via));
			if (s.expires_at)
				fact(T.sub, T.till.format(day(s.expires_at)));
			if (s.traffic_left != null)
				fact(T.traffic, T.gb.format((s.traffic_left / 1073741824).toFixed(1)));
		}
		const steps = Object.keys(T.stages), at = steps.indexOf(s?.stage ?? 'prepare'), to = s?.current ? parseName(s.current).title : s?.current == null && manual ? parts.title : T.auto;
		return [
			h('span', { 'class': 'lamp' }, joining ? spin() : icon(state == 'on' ? 'on' : [ 'off', 'unlinked' ].includes(state) ? 'off' : 'warn')),
			h('div', { 'class': 'say' },
				h('h3', { 'class': 'word', 'data-state': joining ? 'joining' : state }, joining ? this.wish === false ? T.turning_off : T.joining_to.format(to) : T[state][0]),
				joining && state == 'on' ? null : h('p', {}, this.story(s, state))),
			facts.length ? h('dl', { 'class': 'facts' }, facts) : null,
			live ? h('button', { 'class': 'switch', 'role': 'switch', 'data-id': 'switch', 'aria-checked': (this.wish ?? s.enabled) ? 'true' : 'false', 'aria-label': T.switch_label, 'aria-busy': this.wish != null ? 'true' : null, 'disabled': this.wish != null ? '' : null,
				'click': () => s.enabled && s.shut ? this.dialog(T.turn_off, h('p', {}, T.turn_off_text), T.turn_off_ok, () => { this.turn(false); }) : this.turn(!s.enabled) }) : null,
			joining && this.wish !== false ? h('ol', { 'class': 'steps' }, steps.map((k, i) => h('li', { 'class': i < at ? 'done' : i == at ? 'now' : '', 'aria-current': i == at ? 'step' : null }, T.stages[k]))) : null
		];
	},

	// Идёт подключение или смена сервера
	joining(s, state) {
		return this.wish != null || !!s?.linked && LIVE.includes(state) && s.enabled && state != 'no_internet' && !!(s.stage || s.switching || state == 'starting' && !s.error);
	},

	// Переключатель отвечает сразу, не дожидаясь роутера
	turn(on) {
		this.wish = on;
		this.draw(this.last);
		return call.enable(on).catch(() => null).then((r) => {
			this.wish = null;
			if (!r?.ok)
				ui.addTimeLimitedNotification(null, E('p', {}, T.failed), 8000, 'warning');
			return this.refresh();
		});
	},

	choose(name) {
		// Отметку переносим сразу, ответ роутера её подтвердит
		if (this.data)
			this.data = { ...this.data, selected: name || null };
		this.last = { ...this.last, server: name || null, current: null, stage: 'prepare' };
		this.draw(this.last);
		return this.act(() => call.choose(name));
	},

	// Подпись под сервером, который выбран или работает вместо выбранного
	mark(s, name, sel) {
		const now = s.current != null && s.current == (name ?? '');
		if (!sel && !now || !s.enabled || s.state == 'no_internet')
			return null;
		if (this.joining(s, s.state) && (s.current == null ? sel : now))
			return h('span', { 'class': 'live' }, spin(), T.connecting);
		if (s.state == 'on')
			return now ? h('span', { 'class': 'live' }, T.in_use) : s.current != null ? h('span', { 'class': 'live bad' }, T.no_link) : name == null ? null : h('span', { 'class': 'live' }, T.connected);
		return sel && name != null && s.state == 'direct' ? h('span', { 'class': 'live bad' }, T.no_link) : null;
	},

	// title: имя без общей части, когда страна подписана рядом
	plate(s, d, srv, title) {
		const sel = d.selected == srv.name, r = d.results[srv.name] ?? {}, p = parseName(srv.name), t = d.testing;
		const now = t?.kind == 'ping' && (!t.names?.length || t.names.includes(srv.name));
		return h('div', { 'class': 'srv' + (sel ? ' sel' : ''), 'data-server': srv.name },
			h('div', { 'class': 'who' }, title ? null : flagIcon(p.iso), h('div', { 'class': 'name' },
				h('button', { 'class': 'pick', 'data-id': 'pick ' + srv.name, 'aria-label': p.title, 'aria-pressed': sel ? 'true' : 'false', 'click': () => sel ? null : this.choose(srv.name) }, title || p.title),
				this.mark(s, srv.name, sel) ?? h('span', { 'class': 'kind ' + (KINDS[srv.kind] ?? '') }, srv.kind))),
			h('button', { 'class': 'spd num' + (r.delay == null ? ' ask' : ''), 'data-id': 'ping ' + srv.name, 'title': T.ping_one, 'aria-label': T.ping_of.format(p.title) + (r.delay ? ', ' + T.ms.format(r.delay) : ''), 'aria-busy': now ? 'true' : null, 'disabled': t ? '' : null, 'click': () => this.test('ping', [ srv.name ]) },
				now ? spin() : r.delay == null ? T.delay : signal(r.delay)));
	},

	servers(s, d) {
		const list = [ ...d.servers ], auto = list[0]?.auto ? list.shift() : null;
		const pinging = d.testing?.kind == 'ping', lands = new Map(), other = [];
		// По странам, в порядке подписки. Без флага страны и автовыбор самой подписки: в «Другие»
		for (const srv of list) {
			const iso = srv.auto ? null : parseName(srv.name).iso;
			if (!iso || [ 'EU', 'UN' ].includes(iso))
				other.push(srv);
			else
				lands.set(iso, [ ...(lands.get(iso) ?? []), srv ]);
		}
		const grid = (items, titles) => h('div', { 'class': 'grid' + (titles ? '' : ' full') }, items.map((srv, i) => this.plate(s, d, srv, titles?.[i])));
		const land = (iso, name, items) => h('section', { 'class': 'land' }, h('h4', {}, flagIcon(iso), name), grid(items, iso ? shortNames(items) : null));
		// Если в каждой стране по одному серверу, заголовки только мешают
		const titled = [ ...lands.values() ].some((x) => x.length > 1);
		return [
			h('div', { 'class': 'head' }, h('h3', {}, T.servers),
				list.length ? this.button(pinging ? [ spin(), T.pinging ] : T.ping, '', () => this.test('ping', []), { 'disabled': d.testing ? '' : null, 'data-id': 'ping' }) : null),
			this.testError ? h('p', { 'class': 'error', 'role': 'alert' }, this.testError) : null,
			auto ? h('div', { 'class': 'srv auto' + (d.selected == null ? ' sel' : ''), 'data-server': '' },
				h('span', { 'class': 'who' }, h('span', { 'class': 'bolt', 'aria-hidden': 'true' }),
					h('button', { 'class': 'pick', 'data-id': 'pick', 'aria-pressed': d.selected == null ? 'true' : 'false', 'click': () => d.selected == null ? null : this.choose('') }, T.auto),
					h('span', { 'class': 'kind' }, T.auto_hint), this.mark(s, null, d.selected == null))) : null,
			...(titled ? [ ...lands ].map(([ iso, items ]) => land(iso, countryName(iso), items)) : lands.size ? [ grid([ ...lands.values() ].flat()) ] : []),
			!other.length ? null : lands.size ? titled ? land(null, T.other, other) : grid(other) : grid(other)
		];
	},

	speed(s, d) {
		const rows = [ [ '@direct', T.direct_row, '' ], [ '@vpn', T.vpn_row, ' vpn' ] ].filter(([ id ]) => id != '@vpn' || s.state == 'on');
		const max = Math.max(1, ...rows.map(([ id ]) => d.results[id]?.speed ?? 0)), t = d.testing;
		const busy = t?.kind == 'speed' && t.names.includes('@direct');
		return [
			h('div', { 'class': 'head' }, h('h3', {}, T.speed_title),
				this.button(busy ? [ spin(), T.speed_wait ] : T.speed_run, '', () => this.test('speed', rows.map((r) => r[0])), { 'disabled': t ? '' : null, 'data-id': 'speed' })),
			!busy && rows.every(([ id ]) => d.results[id]?.speed == null) ? null : h('div', { 'class': 'meters' }, rows.map(([ id, name, cls ]) => {
				const v = d.results[id]?.speed;
				return h('div', { 'class': 'meter' + cls + (busy ? ' wait' : ''), 'data-meter': id }, h('span', {}, name),
					h('span', { 'class': 'track' }, h('i', { 'style': `width:${v ? Math.max(3, v / max * 100) : 0}%` })),
					h('span', { 'class': 'num' }, busy || v == null ? '' : v ? mbit(v) : T.speed_bad));
			})),
			this.conf?.sources ? h('p', { 'class': 'hint' }, T.speed_hint.format(...this.conf.sources)) : null
		];
	},

	// Список сайтов хранится в браузере
	keepSites() {
		try { localStorage.setItem('aproxy-roof-sites', JSON.stringify(this.sites.map((x) => x.host))); } catch (e) {}
	},

	checkSite(x) {
		x.answer = null;
		this.drawSites();
		return call.route(x.host).catch(() => null).then((r) => {
			x.answer = r ?? { ok: false };
			this.drawSites();
		});
	},

	// По одному: на слабом роутере большие списки читаются долго
	checkSites() {
		const turn = this.siteTurn = {};
		return this.sites.reduce((p, x) => p.then(() => turn == this.siteTurn ? this.checkSite(x) : null), Promise.resolve());
	},

	sitesDue() {
		if (this.path && this.path != this.sitesPath) {
			this.sitesPath = this.path;
			this.checkSites();
		}
	},

	addSite() {
		const input = this.siteBox.querySelector('input');
		let host = null;
		try { host = new URL(/^[a-z]+:\/\//i.test(input.value.trim()) ? input.value.trim() : 'http://' + input.value.trim()).hostname.replace(/^\[|\]$/g, ''); } catch (e) {}
		this.siteError = !host || !/[.:]/.test(host);
		if (this.siteError)
			return this.drawSites();
		const x = { host };
		this.sites = [ x, ...this.sites.filter((s) => s.host != host) ].slice(0, 20);
		input.value = '';
		this.keepSites();
		return this.checkSite(x);
	},

	drawSites() {
		dom.content(this.siteList, flat([
			this.siteError ? h('p', { 'class': 'note err', 'role': 'alert' }, T.site_bad) : null,
			this.sites.map((x) => {
				const a = x.answer, r = a?.ok ? a.route : null;
				const why = !r ? null : r == 'off' ? T.why.off : a.by == 'own' ? [ a.name ? T.why.named.format(a.name) : T.why.own, a.item ? a.item.replace(/^(domain|full):/, '').replace(/^ext:roof-(?:_\w+-)?(.+)\.(site|ip)\.dat:/, '$1:').replace(/^geo(site|ip):.*/, (v) => v.toLowerCase()) : null ].filter(Boolean).join(', ') : T.why[a.by];
				return h('div', { 'class': 'site', 'data-site': x.host },
					h('span', { 'class': 'host' }, x.host),
					h('span', { 'class': 'way' }, h('b', { 'class': r ? 'r-' + r : 'dim' }, r ? this.wayName(r, this.conf?.via, a.via) ?? T.route[r] : a ? T.site_fail : [ spin(), ' ', T.site_wait ]), why ? h('span', { 'class': 'dim' }, why) : null),
					h('button', { 'type': 'button', 'class': 'x', 'aria-label': T.site_drop.format(x.host), 'click': () => { this.sites = this.sites.filter((s) => s != x); this.keepSites(); this.drawSites(); } }, '×'));
			}) ]));
	},

	sitesCard() {
		let saved = [];
		try { saved = JSON.parse(localStorage.getItem('aproxy-roof-sites')) ?? []; } catch (e) {}
		this.sites = (Array.isArray(saved) ? saved : []).filter((x) => typeof x == 'string').slice(0, 20).map((host) => ({ host }));
		this.siteList = h('div', { 'aria-live': 'polite' });
		this.siteBox = this.shelf(T.sites, T.sites_hint, null, h('div', { 'class': 'row site-add pad' },
			h('input', { 'type': 'text', 'inputmode': 'url', 'autocapitalize': 'off', 'autocomplete': 'off', 'spellcheck': 'false', 'placeholder': 'youtube.com', 'aria-label': T.site_label, 'data-id': 'site',
				'keydown': (ev) => { if (ev.key == 'Enter') this.addSite(); } }),
			this.button(T.site_add, '', () => this.addSite(), { 'data-id': 'add site' })), this.siteList);
		return this.siteBox;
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
			shop(T.buy),
			this.linkError ? h('p', { 'class': 'error', 'role': 'alert' }, T.errors[this.linkError] ?? T.errors.other) : null);
	},

	askUnlink() {
		ui.showModal(T.unlink_q, [
			h('p', {}, T.unlink_t), h('p', {}, T.unlink_place),
			h('div', { 'class': 'right' },
				h('button', { 'class': 'cbi-button', 'click': ui.hideModal }, T.cancel), ' ',
				h('button', { 'class': 'cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, () => {
					ui.hideModal();
					return this.act(() => call.unlink()).then(() => this.show('main'));   // ссылку вставляют на «Обзоре»
				}) }, T.unlink))
		]);
	},

	subscription(s, state) {
		const form = state == 'unlinked' || state == 'gone' || this.changing;
		const typed = this.subBox.querySelector('input')?.value;
		const out = s?.linked ? [
			h('div', { 'class': 'head' }, h('div', {}, h('h3', {}, T.sub), s.sub_at ? h('p', { 'class': 'hint' }, T.updated.format(when(s.sub_at))) : null), h('div', { 'class': 'row' },
				this.button(T.reload, '', () => this.act(() => call.refresh().then((r) => wait(3000).then(() => r)))),
				state == 'gone' ? null : this.button(this.changing ? T.cancel : T.change, '', () => { this.changing = !this.changing; this.linkError = null; return this.refresh(); }),
				this.button(T.unlink, 'bad', () => this.askUnlink()))),
			form ? h('div', { 'class': 'pad' }, this.linkForm()) : null
		] : [ this.linkForm() ];
		if (form && typed)
			wait(0).then(() => { const i = this.subBox.querySelector('input'); if (i && !i.value) i.value = typed; });
		return out;
	},

	reloadSettings() {
		return L.resolveDefault(call.settings(), null).then((c) => {
			this.conf = c;
			// Кнопки на странице держат прежний объект, поэтому без изменений его не подменяем
			if (!this.dirty && JSON.stringify(c) != JSON.stringify(this.edit))
				this.edit = c ? JSON.parse(JSON.stringify(c)) : null;
		});
	},

	redraw() {
		this.version = (this.version ?? 0) + 1;
		this.drawSettings();
		this.drawFoot();
	},

	changed(again) {
		const was = this.dirty;
		this.dirty = true;
		this.confError = null;
		this.confSaved = false;
		if (again || !was)
			this.drawBar();
		if (again)
			this.redraw();
	},

	field(label, input) {
		return h('label', { 'class': 'field' }, label, input);
	},

	select(value, options, set, id, quiet) {
		return h('select', { 'data-id': id, 'change': (ev) => { set(ev.target.value); quiet || this.changed(true); } },
			options.map(([ v, text ]) => h('option', { 'value': v, 'selected': v == value ? '' : null }, text)));
	},

	link(text, style, fn, attrs) {
		return h('button', { 'type': 'button', 'class': 'lnk ' + style, 'click': fn, ...(attrs ?? {}) }, text);
	},

	// Окно с формой. ok возвращает текст ошибки или ничего, тогда окно закрывается
	dialog(title, body, okText, ok, remove) {
		const back = document.activeElement?.dataset?.id, note = h('p', { 'class': 'note err', 'role': 'alert' });
		const close = () => { ui.hideModal(); [ ...document.querySelectorAll('.roof [data-id]') ].find((e) => e.dataset.id == back)?.focus(); };
		const main = h('button', { 'type': 'submit', 'class': 'btn2 main', 'data-id': 'dlg ok' }, okText);
		const form = h('form', { 'class': 'roof dlg' + (document.querySelector('.roof:not(.dlg)').classList.contains('dark') ? ' dark' : ''),
			'keydown': (ev) => { if (ev.key == 'Escape') close(); },
			'input': () => { note.textContent = ''; },
			'submit': (ev) => {
				ev.preventDefault();
				main.disabled = true;
				note.textContent = '';
				Promise.resolve(ok()).then((error) => {
					main.disabled = false;
					if (error)
						note.textContent = error;
					else
						close();
				});
			} }, body, note, h('div', { 'class': 'ends' },
				remove ? this.link(T.remove, 'bad', () => { close(); remove(); }, { 'data-id': 'dlg del' }) : null,
				h('div', { 'class': 'row' }, h('button', { 'type': 'button', 'class': 'btn2', 'data-id': 'dlg cancel', 'click': close }, T.cancel), main)));
		// Списком: одну строку LuCI вставит как HTML, а в заголовке бывает имя устройства
		ui.showModal([ title ], form);
		(form.querySelector('[type=radio]:checked') ?? form.querySelector('input, select, textarea'))?.focus();
	},

	input(x, key, id, attrs) {
		return h('input', { 'type': 'text', 'value': x[key], 'data-id': id, 'input': (ev) => x[key] = ev.target.value.trim(), ...(attrs ?? {}) });
	},

	ruleDialog(old) {
		const c = this.edit, r = old ? { ...old, items: [ ...old.items ] } : NEW.rule();
		const name = this.input(r, 'name', 'name', { 'maxlength': '40' }), act = this.select(r.action, this.ways(r.action), (v) => r.action = v, 'act', true);
		const items = h('textarea', { 'rows': '7', 'spellcheck': 'false', 'data-id': 'items', 'input': (ev) => { r.items = ev.target.value.split(/[\n,]+/).map(cleanItem).filter((s) => s && s[0] != '#'); mark(); } }, r.items.join('\n'));
		// Своё действие на время обрыва нужно только правилу «Через VPN»
		const same = c.on_fail.startsWith('via:') ? T.fail_via.format(c.on_fail.slice(4)) : c.on_fail == 'block' ? T.fail_block : T.fail_direct;
		const fails = [ [ '', T.rule_fail_same.format(same.toLowerCase()) ], ...[ 'direct', 'provider', 'block' ].filter((k) => k != 'direct' || c.via || r.on_fail == k).map((k) => [ k, this.failName(k) ]) ].map(([ k, x ]) => [ k, x[0].toUpperCase() + x.slice(1) ]);
		const fail = h('div', {}, this.field(T.rule_fail, this.select(r.on_fail ?? '', fails, (v) => r.on_fail = v || null, 'rule fail', true)), h('p', { 'class': 'note' }, T.rule_fail_hint));
		const showFail = () => { fail.style.display = r.action == 'vpn' ? '' : 'none'; };
		act.addEventListener('change', showFail);
		showFail();
		const has = (list) => list.every((x) => r.items.some((y) => y.toLowerCase() == x));
		const sets = SETS.map(([ key, action, ...list ]) => {
			const title = T.sets[key] ?? key;
			return [ h('button', { 'type': 'button', 'class': 'set', 'data-id': 'set ' + key, 'click': () => {
				const on = has(list), first = !r.items.length;
				r.items = on ? r.items.filter((x) => !list.includes(x.toLowerCase())) : [ ...r.items, ...list.filter((x) => !has([ x ])) ];
				items.value = r.items.join('\n');
				// Название и действие подставляем, пока правило пустое
				if (!on && first && !r.name) {
					name.value = r.name = title;
					act.value = r.action = [ ...act.options ].some((o) => o.value == action) ? action : 'direct';
					showFail();
				}
				mark();
			} }, title), list ];
		});
		const mark = () => sets.forEach(([ b, list ]) => b.setAttribute('aria-pressed', has(list)));
		mark();
		this.dialog(old ? T.edit_rule : T.new_rule, [
			h('div', { 'class': 'field', 'role': 'group', 'aria-label': T.sets_label }, T.sets_label, h('div', { 'class': 'sets' }, sets.map(([ b ]) => b))),
			h('div', { 'class': 'two' }, this.field(T.rule_name, name), this.field(T.act_label, act)),
			this.field(T.items, items),
			h('p', { 'class': 'note' }, T.items_hint),
			fail,
			h('label', { 'class': 'tick' }, h('input', { 'type': 'checkbox', 'checked': r.enabled ? '' : null, 'data-id': 'on', 'change': (ev) => r.enabled = ev.target.checked }), T.enabled)
		], old ? T.done : T.add, () => {
			if (!r.items.length)
				return T.no_items;
			if (r.action != 'vpn')
				r.on_fail = null;
			if (old)
				Object.assign(old, r);
			else
				c.rules.push(r);
			this.changed(true);
		}, old ? () => { c.rules = c.rules.filter((x) => x != old); this.changed(true); } : null);
	},

	// «напрямую» при выбранном интерфейсе называем по имени
	failName(k) {
		return (k == 'direct' && this.edit.via ? this.wayName(k, this.edit.via).toLowerCase().replace(this.edit.via.toLowerCase(), this.edit.via) : null) ?? T.fails[k];
	},

	listDialog(old) {
		const c = this.edit, l = old ? { ...old } : NEW.list();
		this.dialog(old ? T.edit_list : T.new_list, [
			this.field(T.list_name, this.input(l, 'name', 'lname', { 'maxlength': '32', 'spellcheck': 'false' })), h('p', { 'class': 'note' }, T.list_name_hint),
			this.field(T.list_url, this.input(l, 'url', 'lurl', { 'type': 'url', 'spellcheck': 'false', 'placeholder': 'https://' })), h('p', { 'class': 'note' }, T.lists_hint)
		], old ? T.done : T.add, () => {
			if (!/^[a-z0-9][a-z0-9_-]*$/.test(l.name) || c.lists.some((x) => x != old && x.name == l.name))
				return T.bad.list_name.format(l.name);
			if (!/^https:\/\/[^\/]+\//.test(l.url))
				return T.bad.list_url.format(l.name);
			if (old)
				Object.assign(old, l);
			else
				c.lists.push(l);
			this.changed(true);
		}, old ? () => { c.lists = c.lists.filter((x) => x != old); this.changed(true); } : null);
	},

	tunnelDialog() {
		let text = '';
		this.dialog(T.tunnel, [
			this.field(T.tunnel_label, h('textarea', { 'rows': '9', 'spellcheck': 'false', 'autocomplete': 'off', 'data-id': 'tunnel conf', 'input': (ev) => text = ev.target.value })),
			h('p', { 'class': 'note' }, T.tunnel_hint)
		], T.tunnel_add, () => call.addTunnel(text).catch(() => null).then((r) => this.tunnelDone(r, r?.name)));
	},

	// Выбор одного из нескольких, под каждым пояснение. options: [ значение, название, пояснение, вложенное поле ]
	choice(label, value, options, set) {
		return h('div', { 'class': 'opts', 'role': 'radiogroup', 'aria-label': label }, options.map(([ v, title, hint, more ]) => h('label', { 'class': 'opt' },
			h('input', { 'type': 'radio', 'name': 'roof-choice', 'value': v, 'checked': v == value ? '' : null, 'data-id': 'opt ' + v, 'change': () => set(v) }),
			h('span', {}, h('b', {}, title), hint ? h('span', { 'class': 'hint' }, hint) : null, more ?? null))));
	},

	nets() {
		const c = this.edit, out = c.interfaces.map((i) => ({ ...i, text: [ i.proto, i.up ? null : T.via_off ].filter(Boolean).join(', ') }));
		for (const name of [ c.via, c.on_fail.startsWith('via:') ? c.on_fail.slice(4) : null ])
			if (name && !out.some((n) => n.name == name))
				out.push({ name, text: T.via_off });
		return out;
	},

	failDialog() {
		const c = this.edit, nets = this.nets();
		let way = c.on_fail.startsWith('via:') ? 'via' : c.on_fail, net = way == 'via' ? c.on_fail.slice(4) : nets[0]?.name;
		const pick = h('select', { 'data-id': 'fail via', 'aria-label': T.fail_via_opt, 'change': (ev) => { net = ev.target.value; way = 'via'; ev.target.closest('.opt').querySelector('[type=radio]').checked = true; } },
			nets.map((n) => h('option', { 'value': n.name, 'selected': n.name == net ? '' : null }, n.text ? `${n.name} (${n.text})` : n.name)));
		this.dialog(T.on_fail, this.choice(T.on_fail, way, [ [ 'direct', T.fail_direct, T.fail_direct_hint ],
			...(nets.length ? [ [ 'via', T.fail_via_opt, T.fail_via_hint, h('span', { 'class': 'field' }, pick) ] ] : []), [ 'block', T.fail_block, T.fail_block_hint ] ], (v) => way = v),
			T.done, () => { c.on_fail = way == 'via' ? 'via:' + net : way; this.changed(true); });
	},

	keepDialog() {
		const c = this.edit;
		let keep = c.keep ? 'yes' : 'no';
		this.dialog(T.keep, this.choice(T.keep, keep, [ [ 'no', T.keep_no, T.keep_no_hint ], [ 'yes', T.keep_yes, T.keep_yes_hint ] ], (v) => keep = v), T.done, () => { c.keep = keep == 'yes'; this.changed(true); });
	},

	excludeDialog() {
		const c = this.edit, x = { exclude: c.exclude };
		this.dialog(T.exclude, [ this.field(T.exclude_label, this.input(x, 'exclude', 'exclude text', { 'spellcheck': 'false', 'maxlength': '200', 'aria-describedby': 'roof-exclude' })),
			h('p', { 'class': 'note', 'id': 'roof-exclude' }, T.exclude_hint) ], T.done, () => {
			try { new RegExp(x.exclude); } catch (e) { return T.bad.exclude; }
			c.exclude = x.exclude;
			this.changed(true);
		});
	},

	viaDialog() {
		const c = this.edit, nets = this.nets(), x = { via: c.via ?? '', ports: c.ports.join(', ') };
		const tunnel = () => nets.some((n) => n.name == x.via && /^(wireguard|amneziawg)$/.test(n.proto));
		const ports = h('div', {}, this.field(T.ports, this.input(x, 'ports', 'ports', { 'inputmode': 'numeric', 'spellcheck': 'false' })), h('p', { 'class': 'note' }, T.ports_hint));
		const show = () => { ports.style.display = tunnel() ? '' : 'none'; };
		show();
		this.dialog(T.via, [ h('p', { 'class': 'note' }, T.via_hint), h('div', { 'class': 'pickers' }, this.choice(T.via, x.via, [ [ '', T.via_auto, T.via_auto_hint ], ...nets.map((n) => [ n.name, n.name, n.text,
			n.ours ? this.link(T.tunnel_del.format(n.name), 'bad', (ev) => { ev.preventDefault(); this.askTunnel(n.name); }, { 'data-id': 'tunnel del ' + n.name }) : null ]) ], (v) => { x.via = v; show(); })), ports ],
			T.done, () => {
				c.via = x.via;
				c.ports = tunnel() ? x.ports.split(/[\s,]+/).filter(Boolean).map((p) => /^\d+$/.test(p) ? +p : 0) : [];
				if (c.ports.length > 16 || c.ports.some((p) => p < 1 || p > 65535))
					return T.bad.ports;
				this.changed(true);
			});
	},

	dnsDialog() {
		const c = this.edit;
		let dns = c.dns;
		this.dialog(T.dns, this.choice(T.dns, dns, [ [ 'provider', T.dns_provider, T.dns_provider_hint ], [ 'dnscrypt', T.dns_crypt, T.dns_hint ] ], (v) => dns = v), T.done, () => { c.dns = dns; this.changed(true); });
	},

	engineDialog() {
		const c = this.edit;
		let engine = c.engine;
		this.dialog(T.engine, this.choice(T.engine, engine, [ [ 'xray', 'Xray', T.xray_hint ], [ 'sing-box', 'sing-box', T.sb_hint.format(c.singbox.mb ?? 0) ] ], (v) => engine = v), T.done, () => { c.engine = engine; this.changed(true); });
	},

	// Устройства без VPN. mac: правка одного, без него выбор новых
	deviceDialog(mac) {
		const c = this.edit, via = c.via, on = new Set(mac ? [ mac ] : []);
		let way = mac && c.skip_via.includes(mac) || !mac && via ? 'direct' : 'provider';
		const free = c.devices.filter((d) => !c.skip.includes(d.mac) && !c.skip_via.includes(d.mac)).sort((a, b) => (a.name || '~').localeCompare(b.name || '~'));
		const drop = () => { c.skip = c.skip.filter((m) => !on.has(m)); c.skip_via = c.skip_via.filter((m) => !on.has(m)); };
		this.dialog(mac ? this.deviceName(mac) : T.add_device, [
			mac ? null : free.length ? h('div', { 'class': 'pickers' }, free.map((d) => h('label', { 'class': 'tick' },
				h('input', { 'type': 'checkbox', 'data-id': 'dev ' + d.mac, 'change': (ev) => on[ev.target.checked ? 'add' : 'delete'](d.mac) }),
				h('span', {}, d.name || d.mac, ' ', h('span', { 'class': 'dim' }, d.ip ?? ''))))) : h('p', {}, T.no_devices),
			this.choice(T.act_label, way, [ [ 'provider', T.act.provider, T.dev_provider ], [ 'direct', via ? T.through.format(via) : T.via, via ? T.dev_direct : T.dev_direct_off ] ], (v) => way = v),
			h('p', { 'class': 'note' }, T.mac_hint)
		], mac ? T.done : T.add, () => {
			if (!on.size)
				return T.dev_none;
			drop();
			c[way == 'direct' ? 'skip_via' : 'skip'].push(...on);
			this.changed(true);
		}, mac ? () => { drop(); this.changed(true); } : null);
	},

	deviceName(mac) {
		return this.edit.devices.find((d) => d.mac == mac)?.name || mac;
	},

	// Полка: заголовок, кнопка справа, под ними строки
	shelf(title, hint, action, ...rows) {
		return h('section', { 'class': 'shelf' }, h('div', { 'class': 'head' }, h('div', {}, h('h3', {}, title), hint ? h('p', { 'class': 'hint' }, hint) : null), action ? h('div', { 'class': 'row' }, action) : null), rows);
	},

	adder(text, id, fn) {
		return h('button', { 'type': 'button', 'class': 'btn2', 'data-id': id, 'aria-haspopup': 'dialog', 'click': fn }, text);
	},

	// Строка «что и какое значение», правка в окне
	line(id, title, value, fn, ...notes) {
		return h('div', { 'class': 'item' }, h('div', { 'class': 'line' }, h('span', { 'class': 'text' }, this.opener(title, id, fn)), h('span', { 'class': 'val' }, value), h('span', { 'class': 'chev', 'aria-hidden': 'true' })), notes);
	},

	deviceItem(mac) {
		const c = this.edit, d = c.devices.find((x) => x.mac == mac) ?? {}, direct = c.skip_via.includes(mac);
		return h('div', { 'class': 'item', 'data-dev': mac }, h('div', { 'class': 'line' },
			h('span', { 'class': 'text' }, this.opener(this.deviceName(mac), 'device ' + mac, () => this.deviceDialog(mac)), h('span', { 'class': 'dim' }, [ d.ip, d.name ? mac : null ].filter(Boolean).join(', '))),
			h('span', { 'class': 'val' }, h('b', {}, direct ? c.via ? T.through.format(c.via) : T.via : T.act.provider)),
			h('span', { 'class': 'chev', 'aria-hidden': 'true' })));
	},

	ruleItem(r, i) {
		const c = this.edit, name = r.name || r.items[0] || T.empty_rule, more = r.name ? r.items : r.items.slice(1);
		return h('div', { 'class': 'item' + (r.enabled ? '' : ' off'), 'data-rule': i },
			h('div', { 'class': 'line' },
				h('span', { 'class': 'text' }, this.opener(name, 'edit ' + i, () => this.ruleDialog(r)),
					more.length ? h('span', { 'class': 'dim' }, more.slice(0, 3).join(', ') + (more.length > 3 ? ' ' + T.more_items.format(more.length - 3) : '')) : null),
				h('span', { 'class': 'val ' + r.action }, h('b', {}, (r.action == 'direct' ? this.wayName(r.action, c.via) : null) ?? T.act[r.action]), r.action == 'vpn' && r.on_fail ? h('span', { 'class': 'dim' }, T.rule_fail_note.format(this.failName(r.on_fail))) : null, r.enabled ? null : h('span', { 'class': 'dim' }, T.off_mark),
					i ? this.link(T.higher, '', () => { c.rules.splice(i - 1, 0, c.rules.splice(i, 1)[0]); this.changed(true); }, { 'data-id': 'up ' + i, 'aria-label': T.higher + ': ' + name }) : null),
				h('span', { 'class': 'chev', 'aria-hidden': 'true' })));
	},

	// Нажимается вся строка
	opener(name, id, fn) {
		return h('button', { 'type': 'button', 'class': 'pick', 'data-id': id, 'aria-haspopup': 'dialog', 'click': fn }, name);
	},

	listNote(l) {
		if (l.loading)
			return h('p', { 'class': 'note', 'role': 'status' }, spin(), ' ', T.list_wait);
		const out = [];
		if (l.error)
			out.push(h('p', { 'class': 'note err' }, T.list_errors[l.error] ?? T.list_errors.other));
		if (l.missing?.length)
			out.push(h('p', { 'class': 'note err' }, T.list_missing.format(l.missing.join(', '))));
		if (l.at)
			out.push(h('p', { 'class': 'note' }, l.codes.length ? T.list_dat.format(l.codes.length, when(l.at)) : T.list_state.format(l.count, when(l.at))));
		return out.length ? out : h('p', { 'class': 'note' }, T.list_new);
	},

	listItem(l, i) {
		let host = '';
		try { host = new URL(l.url).hostname; } catch (e) {}
		return h('div', { 'class': 'item', 'data-list': i },
			h('div', { 'class': 'line' },
				h('span', { 'class': 'text' }, this.opener(l.name, 'ledit ' + i, () => this.listDialog(l)), h('span', { 'class': 'dim' }, host)),
				h('div', { 'class': 'val' }, this.listNote(l)),
				h('span', { 'class': 'chev', 'aria-hidden': 'true' })));
	},

	coreNote(c) {
		const b = c.singbox;
		if (c.engine != 'sing-box' || this.conf.engine != 'sing-box')
			return null;
		if (b.loading)
			return h('p', { 'class': 'note', 'role': 'status' }, spin(), ' ', T.sb_wait);
		if (!b.installed)
			return h('p', { 'class': 'note err' }, T.sb_errors[b.error] ?? T.sb_errors.other, this.link(T.retry, '', () => this.fetchLists(true), { 'data-id': 'core' }));
		return b.installed != b.version ? this.link(T.sb_update.format(b.version), '', () => this.fetchLists(true), { 'data-id': 'core' }) : null;
	},

	fetchLists(core) {
		return call.updateLists(core).catch(() => null).then((r) => {
			this.confError = r?.ok ? null : r?.error == 'busy' ? T.busy : T.failed;
			this.drawBar();
			this.loading = true;
			return this.reloadSettings().then(() => this.redraw());
		});
	},

	// Туннель создаётся сразу, а выбор интерфейса сохраняется вместе с остальным
	tunnelDone(r, name) {
		if (!r?.ok)
			return T.tunnel_errors[r?.error] ?? T.tunnel_errors.other;
		if (r.installing) {
			this.loading = true;
			return L.resolveDefault(call.settings(), null).then((s) => { this.conf = s ?? this.conf; this.redraw(); return null; });
		}
		return L.resolveDefault(call.settings(), null).then((s) => {
			if (s)
				this.conf = s;
			this.edit.interfaces = this.conf.interfaces;
			if (name && !this.edit.interfaces.some((i) => i.name == name))
				this.edit.interfaces.push({ name, proto: name == 'apr_wg0' ? 'wireguard' : 'amneziawg', up: false, ours: true });
			this.edit.via = name;
			this.edit.ports = [];
			this.changed(true);
		});
	},

	askTunnel(name) {
		ui.showModal(T.tunnel_q.format(name), [
			h('p', {}, T.tunnel_t),
			h('div', { 'class': 'right' },
				h('button', { 'class': 'cbi-button', 'click': ui.hideModal }, T.cancel), ' ',
				h('button', { 'class': 'cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, () => {
					ui.hideModal();
					return call.delTunnel(name).catch(() => null).then((r) => this.tunnelDone(r, '')).then((error) => { if (error) { this.confError = error; this.drawBar(); } });
				}) }, T.remove))
		]);
	},

	tunnelNote(c) {
		const p = this.conf.part;
		return [ p?.loading && p.loading != 'dnscrypt' ? h('p', { 'class': 'note', 'role': 'status' }, spin(), ' ', T.part_wait.format(p.loading == 'awg' ? 'AmneziaWG' : 'WireGuard')) : null,
			p?.tunnel && c.via != p.tunnel ? h('p', { 'class': 'note', 'role': 'status' }, T.part_done.format(p.tunnel)) : null,
			p?.error && p.what != 'dnscrypt' ? h('p', { 'class': 'note err', 'role': 'alert' }, T.tunnel_errors[p.error] ?? T.tunnel_errors.other) : null ];
	},

	// Выбран интерфейс прямого маршрута: называем его, иначе «напрямую» и «через провайдера» не различить
	wayName(way, via, live = via) {
		return !via ? null : way == 'direct' && live ? T.through.format(via) : way == 'provider' ? T.past.format(via) : null;
	},

	ways(now) {
		const via = this.edit.via;
		return Object.entries(T.act).filter(([ k ]) => k != 'provider' || via || now == k).map(([ k, text ]) => [ k, this.wayName(k, via) ?? text ]);
	},

	settingsForm() {
		const c = this.edit, now = this.conf, part = now.part, note = (text, err) => h('p', { 'class': 'note' + (err ? ' err' : '') }, text);
		const net = (name) => { const n = this.nets().find((x) => x.name == name); return [ h('b', {}, name), h('span', { 'class': 'dim' }, n?.text ?? '') ]; };
		return {
			rules: () => [
				this.shelf(T.rules, c.rules.length ? T.rules_hint : T.no_rules, this.adder(T.add_rule, 'add rule', () => this.ruleDialog()),
					(now.stock ?? []).map((s) => [ s.missing.length ? note(T.stock_missing.format(s.missing.map((c) => s.name + ':' + c.toLowerCase()).join(', ')), true) : null, s.error ? note(T.stock_error) : null ]),
					c.rules.map((r, i) => this.ruleItem(r, i))),
				this.shelf(T.devices, T.devices_hint, this.adder(T.add_device, 'add device', () => this.deviceDialog()),
					[ ...c.skip, ...c.skip_via ].sort((a, b) => this.deviceName(a).localeCompare(this.deviceName(b))).map((mac) => this.deviceItem(mac))),
				this.shelf(T.rest, T.from_sub_hint, null, h('div', { 'class': 'pad' },
					h('label', { 'class': 'tick' }, h('input', { 'type': 'checkbox', 'checked': c.rest == 'sub' ? '' : null, 'data-id': 'from sub', 'change': (ev) => { c.rest = ev.target.checked ? 'sub' : 'vpn'; this.changed(true); } }), T.from_sub),
					c.rest == 'sub' ? null : h('div', { 'style': 'max-width:340px;margin-top:4px' }, this.field(T.rest_label, this.select(c.rest, this.ways(c.rest).filter(([ k ]) => k != 'block'), (v) => c.rest = v, 'rest'))))),
				this.shelf(T.lists, T.lists_hint, [ now.lists.length && !this.dirty ? this.button(T.reload_lists, '', () => this.fetchLists(false), { 'data-id': 'lists', 'disabled': c.lists.some((l) => l.loading) ? '' : null }) : null,
					this.adder(T.add_list, 'add list', () => this.listDialog()) ], c.lists.map((l, i) => this.listItem(l, i))) ],
			set: () => [
				this.shelf(T.group_vpn, null, null,
					this.line('on fail', T.on_fail, c.on_fail.startsWith('via:') ? h('b', {}, T.fail_via.format(c.on_fail.slice(4))) : h('b', {}, c.on_fail == 'block' ? T.fail_block : T.fail_direct), () => this.failDialog()),
					this.line('keep', T.keep, h('b', {}, c.keep ? T.keep_yes : T.keep_no), () => this.keepDialog()),
					c.has_auto ? this.line('exclude', T.exclude, c.exclude ? h('b', {}, c.exclude) : '', () => this.excludeDialog(),
						now.exclude && now.exclude == c.exclude ? note(now.excluded.length ? T.excluded.format(now.excluded.map((n) => parseName(n).title).join(', ')) : T.excluded_none) : null) : null),
				this.shelf(T.group_direct, T.group_direct_hint, this.adder(T.tunnel, 'tunnel', () => this.tunnelDialog()),
					this.line('via', T.via, c.via ? net(c.via) : h('b', {}, T.via_auto), () => this.viaDialog(), this.tunnelNote(c)),
					this.line('dns', T.dns, h('b', {}, c.dns == 'dnscrypt' ? T.dns_crypt : T.dns_provider), () => this.dnsDialog(),
						part?.loading == 'dnscrypt' ? note(T.part_wait.format('dnscrypt-proxy2')) : part?.what == 'dnscrypt' ? note(T.dns_error, true) : null)) ]
		}[this.tab]?.() ?? [];
	},

	saveSettings() {
		const c = this.edit;
		return call.saveSettings(c.engine, c.via ?? '', c.ports, c.dns, c.rest, c.rules.map((r) => ({ name: r.name, action: r.action, on_fail: r.on_fail || undefined, enabled: r.enabled, items: r.items })), c.lists.map((l) => ({ name: l.name, url: l.url })), c.skip, c.skip_via, c.exclude, c.on_fail, c.keep)
			.catch(() => null).then((r) => {
				if (!r?.ok) {
					this.confError = (T.bad[r?.error] ?? T.bad.other).format(r?.what ?? '');
					return this.drawBar();
				}
				this.dirty = false;
				this.confError = null;
				this.confSaved = true;
				clearTimeout(this.savedTimer);
				this.applying = this.last?.enabled && this.last?.linked ? Date.now() : 0;
				if (!this.applying)
					this.savedDone();
				this.loading = true;
				return this.reloadSettings().then(() => { this.redraw(); this.drawBar(); return this.refresh(); });
			});
	},

	savedDone() {
		this.applying = 0;
		this.drawBar();
		this.savedTimer = setTimeout(() => { this.confSaved = false; this.drawBar(); }, 4000);
	},

	drawBar() {
		this.put(this.barBox, [ this.dirty, this.confError, this.confSaved, !!this.applying, this.last?.state ], () => !this.dirty && !this.confError && !this.confSaved ? [] : [ h('div', { 'class': 'bar', 'role': 'status' },
			this.dirty ? this.button(T.save, 'main', () => this.saveSettings(), { 'data-id': 'save' }) : null,
			this.dirty ? this.button(T.discard, '', () => { this.dirty = false; this.confError = null; return this.reloadSettings().then(() => { this.redraw(); this.drawBar(); }); }, { 'data-id': 'discard' }) : null,
			h('span', { 'class': 'note' + (this.confError ? ' err' : '') }, this.confError ?? (this.dirty ? T.unsaved : this.applying ? [ spin(), ' ', T.applying ] : this.last?.state == 'on' ? T.applied : T.saved))) ]);
	},

	// Во время правки перерисовываем только по действию пользователя
	drawSettings() {
		if (this.edit)
			this.put(this.confBox, [ this.tab, this.version, this.dirty ? null : this.edit ], () => this.settingsForm());
	},

	about(s) {
		const u = this.sawUpdate && !s.updating ? s.update : null;
		const text = s.updating ? T.updating : this.updateError ?? (u ? T.up[u.result] ?? T.up[u.reason] ?? T.up.other : null);
		const c = this.edit;
		return [ h('div', { 'class': 'head' }, h('div', {}, h('h3', {}, T.group_app)), h('a', { 'href': 'https://github.com/@REPO@/releases', 'target': '_blank', 'rel': 'noreferrer' }, T.news)),
			c ? this.line('engine', T.engine, h('b', {}, c.engine == 'sing-box' ? 'sing-box' : 'Xray'), () => this.engineDialog(), this.coreNote(c)) : null,
			h('div', { 'class': 'item' }, h('div', { 'class': 'line still' }, h('b', { 'class': 'text' }, T.version), h('span', { 'class': 'val' },
				h('span', {}, s.engine == 'sing-box' ? 'Aproxy Roof %s, sing-box %s'.format(s.version, s.singbox_version) : 'Aproxy Roof %s, Xray %s'.format(s.version, s.xray_version)),
				s.engine == 'sing-box' ? null : this.button(T.update, '', () => call.update().catch(() => null).then((r) => {
					this.updateError = r?.ok ? null : r?.error == 'busy' ? T.busy : T.failed;
					this.sawUpdate = !!r?.ok;
					return this.refresh();
				}), { 'data-id': 'update', 'disabled': s.updating ? '' : null }))),
				text ? h('p', { 'class': 'note', 'data-update': u?.result ?? '' }, text) : null)
		];
	},

	loadLog() {
		return L.resolveDefault(call.log(), null).then((log) => { this.log = log; this.drawLog(); });
	},

	drawLog() {
		const log = this.log, from = this.logFrom ?? '';
		if (log && document.activeElement != this.logLevel)
			this.logLevel.value = log.level;
		this.logShown = (log?.lines ?? []).filter((x) => !from || (x.from == 'aproxy-roof') == (from == 'own'));
		this.put(this.logList, [ !!log, this.logShown ], () => !log ? [ h('p', { 'class': 'note err' }, T.log_error) ] : !this.logShown.length ? [ h('p', { 'class': 'hint' }, T.log_empty) ]
			: this.logShown.map((x) => h('div', { 'class': x.level }, h('span', { 'class': 'dim' }, stamp(x.at)), h('span', { 'class': 'dim' }, x.from == 'aproxy-roof' ? 'roof' : x.from), h('span', { 'class': 'msg' }, x.text))));
	},

	setLogLevel(level) {
		this.logNote.textContent = '';
		return call.setLog(level).catch(() => null).then((r) => { if (!r?.ok) this.logNote.textContent = T.log_level_error; return this.loadLog(); });
	},

	saveLog() {
		const text = this.logShown.map((x) => `${new Date(x.at).toISOString()} ${x.from} ${x.level}: ${x.text}`).join('\n') + '\n', url = URL.createObjectURL(new Blob([ text ], { type: 'text/plain' }));
		h('a', { 'href': url, 'download': 'aproxy-roof.log' }).click();
		setTimeout(() => URL.revokeObjectURL(url), 1000);
	},

	// Правки остаются при переходе между вкладками, панель сохранения видна везде
	show(tab) {
		this.tab = this.edit ? tab : 'main';
		this.tabBox.style.display = this.edit ? '' : 'none';
		history.replaceState(null, '', '#' + this.tab);
		for (const b of this.tabBox.children) {
			b.setAttribute('aria-selected', b.dataset.tab == this.tab ? 'true' : 'false');
			b.tabIndex = b.dataset.tab == this.tab ? 0 : -1;
		}
		this.mainPanel.style.display = this.tab == 'main' ? '' : 'none';
		this.confPanel.style.display = [ 'main', 'log' ].includes(this.tab) ? 'none' : '';
		this.logPanel.style.display = this.tab == 'log' ? '' : 'none';
		if (this.tab == 'log')
			this.loadLog();
		this.confPanel.setAttribute('aria-labelledby', 'roof-tab-' + this.tab);
		this.siteBox.style.display = this.tab == 'rules' && this.live ? '' : 'none';
		this.setBox.style.display = this.tab == 'set' ? '' : 'none';
		if (this.tab == 'rules')
			this.sitesDue();
		if (!this.applying)
			this.confSaved = false;
		this.drawBar();
		this.drawSettings();
	},

	drawFoot() {
		const s = this.last;
		this.put(this.foot, [ s?.version, s?.engine, s?.singbox_version, s?.xray_version, s?.updating, this.sawUpdate && s?.update, this.updateError, this.version, this.conf?.singbox, this.dirty ? null : this.edit?.engine ], () => s ? this.about(s) : []);
	},

	draw(s) {
		// Роутер пропал: остальное на странице не трогаем
		if (s?.state == 'lost') {
			this.heroBox.className = 'hero warn';
			return this.put(this.heroBox, 'lost', () => this.hero(s, 'lost'));
		}
		this.last = s;
		this.follow(s);
		if (this.applying && Date.now() - this.applying > 1500 && !this.joining(s, s?.state) && !s?.loading)
			this.savedDone();
		const state = !s ? 'stopped' : T[s.state] ? s.state : 'stopped', d = this.data;
		const live = s?.linked && LIVE.includes(state) && d?.servers?.length;
		const joining = this.joining(s, state);
		this.heroBox.className = 'hero' + (joining ? ' join' : state == 'on' ? ' on' : [ 'off', 'unlinked', 'starting' ].includes(state) ? '' : ' warn');
		this.put(this.heroBox, [ state, s?.via, s?.via_ok, s?.error, s?.engine, s?.enabled, s?.server, s?.delay, s?.expires_at, s?.traffic_left, s?.blocked, s?.spare, s?.rules, s?.shut, s?.current, joining && [ s?.stage, this.wish ] ], () => this.hero(s, state));
		this.live = !!live;
		this.siteBox.style.display = live && this.tab == 'rules' ? '' : 'none';
		for (const box of [ this.serverBox, this.speedBox, this.adBox ])
			box.style.display = live ? '' : 'none';
		if (live) {
			this.put(this.serverBox, [ d, joining, s.state, s.enabled, s.current, this.testError ], () => this.servers(s, d));
			this.put(this.speedBox, [ d.results['@direct'], d.results['@vpn'], d.testing, s.state ], () => this.speed(s, d));
		} else {
			this.testError = null;
		}
		// Маршрут мог смениться: сервер, режим, правила
		this.path = live && !s.loading ? JSON.stringify([ state, s?.via_ok, s?.engine, this.version ]) : null;
		if (this.tab == 'rules')
			this.sitesDue();
		// Пока подписка не работает, она на главной, потом в настройках
		const home = LIVE.includes(state) && this.edit ? this.setBox : this.mainPanel;
		if (this.subBox.parentNode != home)
			home.insertBefore(this.subBox, home.firstChild == this.foot ? this.foot : null);
		this.subBox.className = s?.linked ? 'shelf' : 'part';
		this.put(this.subBox, [ s?.linked, state == 'unlinked' || state == 'gone' ? state : '', s?.sub_at, this.changing, this.linkError ], () => this.subscription(s, state));
		this.drawSettings();
		// Первое подключение: измеряем отклик
		if (live && state == 'on' && !d.testing && !this.pinged && !d.servers.some((x) => d.results[x.name]?.delay != null) && d.servers.length > 1) {
			this.pinged = true;
			this.test('ping', []);
		}
		if (!live)
			this.pinged = false;
		// Только если обновление шло при открытой странице
		this.sawUpdate = this.sawUpdate || !!s?.updating;
		this.drawFoot();
	},

	render([ s, d, c ]) {
		setLang(c?.lang);
		this.conf = c;
		this.edit = c ? JSON.parse(JSON.stringify(c)) : null;
		this.loading = s?.loading;
		this.data = d;
		this.revision = s?.revision;
		this.heroBox = h('div', { 'class': 'hero', 'aria-live': 'polite' });
		this.serverBox = h('section', { 'class': 'part' });
		this.speedBox = h('section', { 'class': 'part' });
		this.sitesCard();
		this.subBox = h('section', { 'class': 'part' });
		this.confBox = h('div', { 'class': 'conf' });
		this.barBox = h('div', { 'style': 'position:sticky;bottom:0;z-index:2' });
		this.foot = h('section', { 'class': 'shelf', 'aria-live': 'polite' });
		this.setBox = h('div', {}, this.foot);
		this.mainPanel = h('div', { 'role': 'tabpanel', 'aria-labelledby': 'roof-tab-main' }, this.heroBox, this.serverBox, this.speedBox, this.adBox = shop(T.ad));
		this.confPanel = h('div', { 'role': 'tabpanel' }, this.confBox, this.siteBox, this.setBox);
		this.logPanel = h('div', { 'role': 'tabpanel', 'aria-labelledby': 'roof-tab-log' },
			h('div', { 'class': 'logbar' },
				this.field(T.log_from, h('select', { 'data-id': 'log from', 'change': (ev) => { this.logFrom = ev.target.value; this.drawLog(); } }, [ [ '', T.log_all ], [ 'own', 'Aproxy Roof' ], [ 'core', T.log_core ] ].map(([ v, text ]) => h('option', { 'value': v }, text)))),
				this.field(T.log_level, this.logLevel = h('select', { 'data-id': 'log level', 'aria-describedby': 'roof-log', 'change': (ev) => this.setLogLevel(ev.target.value) }, [ 'error', 'warning', 'info', 'debug' ].map((v) => h('option', { 'value': v }, v)))),
				this.button(T.log_save, '', () => this.saveLog(), { 'data-id': 'log save' })),
			h('p', { 'class': 'hint', 'id': 'roof-log' }, T.log_hint), this.logNote = h('p', { 'class': 'note err', 'role': 'alert' }), this.logList = h('div', { 'class': 'logs', 'tabindex': '0', 'role': 'log', 'aria-live': 'off', 'aria-label': T.tabs.log }));
		this.tabBox = h('div', { 'class': 'roof-tabs', 'role': 'tablist', 'aria-label': T.sections, 'keydown': (ev) => {
			const all = Object.keys(T.tabs), step = { ArrowRight: 1, ArrowLeft: -1 }[ev.key];
			if (!step)
				return;
			ev.preventDefault();
			this.show(all[(all.indexOf(this.tab) + step + all.length) % all.length]);
			this.tabBox.querySelector('[aria-selected=true]').focus();
		} }, Object.entries(T.tabs).map(([ k, text ]) => h('button', { 'type': 'button', 'role': 'tab', 'id': 'roof-tab-' + k, 'data-tab': k, 'click': () => this.show(k) }, text)));
		const root = h('div', { 'class': 'roof' }, h('div', { 'class': 'cap' }, h('h2', {}, 'Aproxy Roof'), this.tabBox), this.mainPanel, this.confPanel, this.logPanel, this.barBox);
		// Тёмная тема определяется по цвету текста
		const tone = () => { const c = getComputedStyle(root).color.match(/[\d.]+/g); root.classList.toggle('dark', c && +c[0] + +c[1] + +c[2] > 382); };
		requestAnimationFrame(tone);
		matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => requestAnimationFrame(tone));
		this.show(T.tabs[location.hash.slice(1)] ? location.hash.slice(1) : 'main');
		this.draw(s);
		poll.add(() => Promise.all([ this.refresh(), this.tab == 'log' ? this.loadLog() : null ]), 3);
		return E([ h('style', {}, CSS), root ]);
	}
});
