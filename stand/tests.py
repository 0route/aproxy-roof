"""Проверки стенда. Порядок важен: установка, подключение, работа, отказы, обновления, удаление."""
import json, os, re, shlex, shutil, time


def load(m):
    g = globals()
    for k in ('r', 'home', 'st', 'state', 'get', 'udp', 'quic', 'wan', 'eq', 'wait', 'direct_ok', 'net_state', 'free_mem', 'free_disk', 'rss', 'measures',
              'wg', 'test', 'subscription', 'xray', 'index', 'MIRROR', 'KEY', 'build', 'sh', 'VPN4', 'WAN4', 'HOME6', 'RUN', 'ARCH', 'SLOW', 'VER', 'ROOT', 'C'): g[k] = getattr(m, k)
    g['M'] = m; define()


def refresh(): r('ubus call aproxy-roof refresh')
def through(): eq(get('vpn.example'), VPN4, 'сайт из правил'); eq(get('direct.example'), WAN4, 'остальное')
def job_done(sec=300):
    t = int(r('date +%s')); r('ubus call aproxy-roof update')
    return wait('итог обновления', lambda: (lambda s: s['update'] if not s['updating'] and s.get('update') and s['update']['at'] >= t else None)(st()), sec, 1)
def set_link(url): return json.loads(r('ubus call aproxy-roof set_link ' + shlex.quote(json.dumps({'url': url}))))
def pid():   # без процесса проверки конфига
    return r('for p in $(pidof xray); do grep -q aproxy-roof/xray.json /proc/$p/cmdline && echo $p; done', False).stdout.strip()
def setup(out='aproxy-roof', sec=180):
    """Скрипт установки, как из выпуска на GitHub."""
    x = r(f'wget -qO /tmp/install.sh https://aproxy.net/{out}/install.sh; ROOF_URL=https://aproxy.net/{out} sh /tmp/install.sh 2>&1', False, sec); return x.returncode, x.stdout
def checked(sec=90): wait('большая проверка', lambda: st()['checked'], sec)
def link_url(): return 'https://sub.example/s/' + M.panel.token
def settings(**a):
    s = json.loads(r('ubus call aproxy-roof settings')); d = {'engine': s['engine'], 'via': s.get('via') or '', 'ports': s['ports'], 'dns': s['dns'], 'rest': s['rest'], 'skip': s['skip'], 'skip_via': s['skip_via'], 'exclude': s['exclude'], 'on_fail': s['on_fail'], 'keep': s['keep'], 'rules': s['rules'], 'lists': [{'name': l['name'], 'url': l['url']} for l in s['lists']]}
    return json.loads(r('ubus call aproxy-roof set_settings ' + shlex.quote(json.dumps({**d, **a}, ensure_ascii=False))))
def tunnel(text): return json.loads(r('ubus call aproxy-roof add_tunnel ' + shlex.quote(json.dumps({'conf': text}))))
WGCONF = '[Interface]\nPrivateKey = {b}\nAddress = 10.77.0.2/24\n[Peer]\nPublicKey = {a}\nEndpoint = 45.90.0.1:51820\nAllowedIPs = 0.0.0.0/0\n'
def rule(action, *items, **k): return {'name': '', 'action': action, 'enabled': True, 'items': list(items), **k}
def own(sec=60, **a):
    """Сохранить настройки и дождаться нового конфига."""
    eq(settings(**a), {'ok': True}); time.sleep(1); wait('настройки применены', lambda: (lambda s: not s['switching'] and not s['loading'])(st()), sec); state('on', 60)
def blocked(host): x = home(f'curl -4 -s -m 6 http://{host}/', False); return x.returncode != 0
def ver(): s = st(); return s['version'], s['xray_version']


def define():
    @test
    def refusal():
        """отказ словами: не тот OpenWrt, мало места, испорченный пакет, нет зависимостей"""
        w = r('sort /etc/apk/world')
        r('cp /etc/openwrt_release /tmp/rel; sed -i "s/25.12.7/24.10.2/" /etc/openwrt_release')
        x = setup(); assert x[0] and 'Нужен OpenWrt 25.12' in x[1], x
        # установка мимо скрипта
        x = r(f'wget -qO /tmp/a.apk https://aproxy.net/aproxy-roof/aproxy-roof-{VER["PKG_VERSION"]}.apk; apk update >/dev/null; apk add --allow-untrusted /tmp/a.apk 2>&1', False); r('cp /tmp/rel /etc/openwrt_release')
        assert x.returncode and 'Нужен OpenWrt 25.12' in x.stdout, x.stdout
        r('apk del aproxy-roof; rm -f /tmp/a.apk', False)
        free = free_disk(); r(f'dd if=/dev/urandom of=/etc/filler bs=1M count={free - 30} 2>/dev/null; sync')
        x = setup(); r('rm /etc/filler; sync'); assert x[0] and 'Мало места' in x[1], x
        # испорченный пакет
        p = f'{RUN}/www/aproxy-roof/aproxy-roof-{VER["PKG_VERSION"]}.apk'; keep = open(p, 'rb').read(); open(p, 'wb').write(keep[:-1] + b'x'); x = setup(); open(p, 'wb').write(keep)
        assert x[0] and 'скачался с ошибкой' in x[1], x
        # нет зависимостей
        os.rename(MIRROR, MIRROR + '.x'); x = setup(); os.rename(MIRROR + '.x', MIRROR); assert x[0] and 'не установлен' in x[1], x
        eq(r('sort /etc/apk/world'), w, 'список пакетов'); eq(r('ls -d /usr/bin/xray /usr/lib/aproxy-roof /usr/share/aproxy-roof /etc/config/aproxy-roof 2>/dev/null', False).stdout, '', 'остались файлы')
        eq(net_state(), M.before, 'сеть после отказа')

    @test
    def install():
        """установка скриптом, Xray из репозитория OpenWrt"""
        d = free_disk()
        w = r('cat /etc/apk/world'); x = setup(); assert x[0] == 0 and 'Готово' in x[1], x
        eq(sorted(r('cat /etc/apk/world').split()), sorted(w.split() + ['aproxy-roof']), 'список пакетов'); eq(ver()[1], VER['XRAY'])
        measures.append(('место на флеше: пакеты целиком, МБ', d - free_disk()))
        state('unlinked', 20); direct_ok()
        measures.append(('служба (ucode), МБ RSS', round(rss('roofd.uc'), 1)))

    @test
    def connect():
        """подключение ссылкой: отказы словами, номер устройства, трафик пошёл, секрет не виден"""
        C = M.panel
        for u in ('http://sub.example/s/x', 'vless://abc', 'https://sub.example/s/x y', "https://sub.example/s/';reboot", ''): eq(set_link(u)['error'], 'link', u)
        eq(set_link('https://sub.example/s/other')['error'], 'gone')
        for p, e in (('bad', 'bad'), ('expired', 'expired'), ('off', 'offline')): C.panel = p; eq(set_link(link_url())['error'], e)
        C.panel = 'active'; C.hwids = {'phone'}; C.places = 1; eq(set_link(link_url())['error'], 'places'); C.places = 2
        C.sub, keep = '[' + ' ' * 5000000 + ']', C.sub; eq(set_link(link_url())['error'], 'bad', 'слишком большой ответ'); C.sub = keep
        eq(st()['state'], 'unlinked'); direct_ok()
        eq(set_link('  ' + link_url() + ' '), {'ok': True}); state('on', 90); through()
        h = C.sub_headers; assert re.fullmatch(r'aproxy-roof-[0-9a-f]{32}', h['x-hwid']) and h['user-agent'] == 'AproxyRoof/' + VER['PKG_VERSION'], h
        eq((h['user-agent'], h['x-device-os'], h['x-ver-os']), ('AproxyRoof/' + VER['PKG_VERSION'], 'OpenWrt', '25.12.7')); assert h['x-device-model']
        eq(st()['expires_at'], '2027-02-01T12:00:00Z'); eq(C.paths[-1], '/s/' + C.token + '/json', 'адрес готового конфига')
        time.sleep(5)
        measures.append(('Xray в работе, МБ RSS', round(rss('^/usr/bin/xray run'), 1))); measures.append(('служба в работе, МБ RSS', round(rss('roofd.uc'), 1)))
        measures.append(('с Aproxy Roof: свободно памяти, МБ', free_mem()))
        eq(r('ls -ld /proc/$(pidof xray)').split()[2], 'aproxy-roof', 'Xray не от root'); eq(r('ls -ld /var/run/aproxy-roof').split()[0], 'drwxr-x---', 'права на рабочую папку')
        for c in ('logread', 'ubus call aproxy-roof status', 'ps -w', 'uci show aproxy-roof'): assert C.token not in r(c), 'ссылка видна: ' + c
        x = r('grep -rl ' + C.token + ' /etc /var/run /tmp 2>/dev/null', False).stdout.split(); eq(x, ['/etc/aproxy-roof/state.json'], 'где лежит ссылка')
        eq([x.split()[0] for x in r('ls -ld /etc/aproxy-roof /etc/aproxy-roof/state.json /etc/aproxy-roof/sub.json').splitlines()], ['drwx------', '-rw-------', '-rw-------'], 'права')
        x = r('netstat -lntu | grep -E "178(01|53|80)"'); assert '0.0.0.0' not in x.replace('0.0.0.0:*', '') and ' :::1' not in x.replace(':::*', ''), x

    @test
    def rules():
        """TCP и UDP по правилам; наш сервер и сайт мимо туннеля; роутер доступен"""
        through(); eq(udp('45.90.3.1'), VPN4, 'UDP по правилу'); eq(udp('45.90.3.2'), WAN4, 'UDP напрямую')
        eq(quic('45.90.3.2', 'direct.example'), WAN4, 'QUIC напрямую')
        eq(home('curl -s -o /dev/null -w "%{http_code}" http://192.168.1.1/').strip(), '200', 'LuCI')
        eq(home(f'curl -sS --cacert {RUN}/tls/ca.pem -o /dev/null -w "%{{http_code}}" https://aproxy.net/aproxy-roof/install.sh').strip(), '200', 'aproxy.net из дома')
        x = r('nft list table inet aproxy-roof'); assert '45.90.1.10 . 443' in x and '45.90.1.11 . 443' in x and '45.90.2.1' not in x, x

    @test
    def dns():
        """DNS: имена из туннеля провайдер не видит, чужой DNS на устройстве тоже перехвачен"""
        r('killall -HUP dnsmasq'); time.sleep(6); t = time.time(); D = M.dns   # TTL на стенде 5 с
        eq(home('dig +short @192.168.1.1 vpn.example').strip(), '45.90.3.1', 'ответ'); eq(home('dig +short @192.168.1.1 AAAA vpn.example').strip(), '2a0f:9000:3::1', 'AAAA')
        eq(home('dig +short @8.8.8.8 vpn.example').strip(), '45.90.3.1', 'чужой DNS'); eq(home('dig +short +tcp @9.9.9.9 vpn.example').strip(), '45.90.3.1', 'чужой DNS по TCP')
        eq(home('dig +short @192.168.1.1 TXT vpn.example').strip(), '"test"', 'TXT')
        eq(D.asked('vpn.example', t, '45.90.0.1'), [], 'провайдер видел запрос')
        eq({x[2] for x in D.asked('vpn.example', t, '1.1.1.1')}, {VPN4}, 'откуда спросили публичный DNS')
        eq(home('dig +short @192.168.1.1 direct.example').strip(), '45.90.3.2', 'прямое имя'); assert D.asked('direct.example', t, '45.90.0.1'), 'прямое имя спросили не у провайдера'
        assert home('dig +short @192.168.1.1 OpenWrt.lan').strip(), 'местное имя'
        a = time.time(); home('dig +short @192.168.1.1 TYPE65 vpn.example'); assert time.time() - a < 1.5, 'запрос HTTPS-записи висит'

    @test
    def ipv6():
        """IPv6: адреса из правил идут через сервер, остальные напрямую"""
        r('ip -6 neigh flush dev eth1; ping -6 -c1 -W3 2a0f:9000::1')   # поиск соседей IPv6 с самого роутера
        eq(udp('2a0f:9000:3::1', 6), '2a0f:9000:9::9', 'UDP из правил'); assert udp('2a0f:9000:3::2', 6) in ('2a0f:9000::2', HOME6), 'UDP напрямую'
        x = get('vpn.example', 6); assert x in (VPN4, '2a0f:9000:9::9'), 'мимо туннеля: ' + x
        x = get('[2a0f:9000:3::1]', 6); eq(x, '2a0f:9000:9::9', 'по адресу')
        assert get('direct.example', 6) in ('2a0f:9000::2', HOME6, WAN4)

    @test
    def attack():
        """вредная подписка и имена, ведущие внутрь дома: ни команд на роутере, ни входа в домашнюю сеть"""
        good = M.panel.sub; code = lambda h: home(f'curl -s -m 4 -o /dev/null -w "%{{http_code}}" -H "Host: {h}" http://45.90.3.2/cgi-bin/luci/', False).stdout.strip()
        eq(code('direct.example'), '200', 'обычный сайт'); own = home('curl -s -m 4 http://192.168.1.1/')
        # Без запрета открывается страница роутера
        def inside(h): return home(f'curl -s -m 4 -H "Host: {h}" http://45.90.3.2/', False).stdout
        for h in ('loop.example', 'lan.example'):
            assert inside(h) != own, h
        r('nft delete table inet guard_aproxy-roof'); eq([inside('loop.example') == own, inside('lan.example') == own], [True, True], 'без запрета')
        wait('запрет вернулся сам', lambda: 'guard_aproxy-roof' in r('nft list tables'), 20); state('on', 60); assert inside('loop.example') != own
        through(); eq(udp('45.90.3.1'), VPN4, 'UDP')
        evil = json.loads(good); evil[0]['remarks'] = 'Зло'; o = evil[0]['outbounds']; name = 'a.example\nid > /tmp/PWNED\n#'
        o.append({'tag': 'proxy-3', 'protocol': 'vless', 'settings': {'address': name, 'port': 443, 'id': M.UUID, 'encryption': 'none'}})
        o[0]['settings']['vnext'][0]['users'][0]['reverse'] = {'tag': 'back'}
        o[0]['streamSettings']['realitySettings']['masterKeyLog'] = '/tmp/keys'
        o.append({'tag': 'zero', 'protocol': 'VLESS', 'settings': {'address': '45.90.1.10', 'port': 443, 'id': M.UUID, 'encryption': 'none'}, 'streamSettings': {'security': 'tls', 'tlsSettings': {'serverName': 'x', 'certificates': [{'certificateFile': '/dev/zero', 'keyFile': '/dev/zero'}]}}})
        M.panel.sub = json.dumps(evil, ensure_ascii=False); refresh(); time.sleep(12); state('on', 90)
        call = r("ubus call aproxy-roof test '{\"kind\":\"ping\",\"names\":[]}'"); wait('проверка', lambda: not st()['testing'], 60)
        eq(r('ls /tmp/PWNED /tmp/keys', False).stdout, '', 'команда выполнилась'); x = r('cat /var/run/aproxy-roof/xray.json'); assert '/dev/zero' not in x and 'reverse' not in x and 'masterKeyLog' not in x
        t = time.time(); M.panel.sub = '[' + '0,' * 450000 + '0]'; refresh(); time.sleep(4); eq(st()['state'], 'on'); assert rss('roofd.uc') < 20, 'память службы'
        M.panel.sub = good; refresh(); wait('возврат', lambda: 'Зло' not in r('cat /etc/aproxy-roof/sub.json'), 120); state('on', 90); through()

    def check_rules():
        own(rules=[rule('direct', 'vpn.example'), rule('vpn', '45.90.3.2')]); eq(get('vpn.example'), WAN4, 'своё правило важнее подписки'); eq(get('direct.example'), VPN4, 'правило по адресу')
        own(rules=[rule('vpn', 'full:vpn.example'), rule('direct', 'keyword:example')]); eq(get('vpn.example'), VPN4, 'первое правило сверху'); eq(get('direct.example'), WAN4)
        own(rules=[rule('block', 'direct.example'), rule('block', 'vpn.example', enabled=False)]); assert blocked('direct.example'), 'не заблокирован'; eq(get('vpn.example'), VPN4, 'выключенное правило')
        own(rules=[], rest='vpn'); eq(get('direct.example'), VPN4, 'всё через VPN'); eq(udp('45.90.3.2'), VPN4, 'UDP'); eq(home('curl -s -o /dev/null -w "%{http_code}" http://192.168.1.1/').strip(), '200', 'LuCI')
        t = time.time(); r('killall -HUP dnsmasq'); time.sleep(6); home('dig +short @192.168.1.1 direct.example'); eq(M.dns.asked('direct.example', t + 5, '45.90.0.1'), [], 'провайдер видел запрос')
        own(rules=[rule('vpn', 'vpn.example')], rest='direct'); eq(get('vpn.example'), VPN4); eq(get('direct.example'), WAN4); eq(udp('45.90.3.1'), WAN4, 'остальное напрямую')
        own(rules=[], rest='sub'); through()

    def check_route():
        go = lambda h: json.loads(r("ubus -t 30 call aproxy-roof route '" + json.dumps({'host': h}) + "'"))
        ip = {WAN4: ('direct', 'provider'), VPN4: ('vpn',)}
        own(rules=[dict(rule('block', 'reklama.example'), name='Реклама'), rule('direct', 'vpn.example'), rule('vpn', 'direct.example', '45.90.3.2/32')], rest='sub')
        for h in ('vpn.example', 'direct.example'): x = go(h); assert x['route'] in ip[get(h)] and x['by'] == 'own', (h, x)
        x = go('www.reklama.example'); eq((x['route'], x['name'], x['item']), ('block', 'Реклама', 'domain:reklama.example')); eq(go('45.90.3.2')['route'], 'vpn'); eq(go('$(id)').get('error'), 'site')
        own(rules=[]); 
        for h in ('vpn.example', 'direct.example'): x = go(h); assert x['route'] in ip[get(h)] and x['by'] == 'sub', (h, x)
        own(rest='direct'); x = go('vpn.example'); eq((x['route'], x['by'], get('vpn.example')), ('direct', 'rest', WAN4)); own(rest='sub')
        eq(r('ls /var/run/aproxy-roof | grep -c route-', False).stdout.strip(), '0')

    @test
    def own_rules():
        """свои правила: порядок, адреса, блокировка, остальной трафик, неверные записи"""
        for a, e in (({'rules': [rule('vpn', 'a b')]}, 'item'), ({'rules': [rule('vpn', 'нет.рф')]}, 'item'), ({'rules': [rule('vpn', 'chuzhoy:ru')]}, 'item'), ({'rules': [rule('vpn')]}, 'rule'), ({'rules': [rule('root', 'a.example')]}, 'rule'),
                     ({'lists': [{'name': '../x', 'url': 'https://x.example/a'}]}, 'list_name'), ({'lists': [{'name': 'x', 'url': "https://x.example/';id"}]}, 'list_url'), ({'via': 'lan'}, 'via'), ({'via': 'a;id'}, 'via')): eq(settings(**a).get('error'), e, str(a))
        check_rules()
        own(rules=[rule('vpn', 'geosite:net-takogo', 'geosite:youtube', 'geoip:telegram')]); through()   # раздела нет: остальное работает
        x = r('uci show aproxy-roof'); assert 'geosite:youtube' in x, x
        wait('о пропущенном разделе сказано', lambda: [x['missing'] for x in json.loads(r('ubus call aproxy-roof settings'))['stock']] == [['NET-TAKOGO']], 40)
        # Большого раздела в пакете нет, роутер качает только его
        own(120, rules=[dict(rule('direct', 'geosite:refilter'), name='Большой')]); wait('раздел скачан', lambda: r('ls /usr/share/aproxy-roof/geo | grep roof-_full-geosite.site.dat', False).stdout, 90); state('on', 60)
        size = int(r('wc -c < /usr/share/aproxy-roof/geo/roof-_full-geosite.site.dat')); assert 1000000 < size < 2000000, size
        wait('раздел в правилах', lambda: json.loads(r('ubus -t 30 call aproxy-roof route \'{"host":"rutracker.org"}\'')).get('name') == 'Большой', 60); state('on', 60)
        own(rules=[]); wait('раздел удалён', lambda: not r('ls /usr/share/aproxy-roof/geo | grep roof-_full', False).stdout, 30)
        check_route()
        own(rules=[]); through()

    @test
    def sub_geo():
        """подписка со своими геофайлами: раздел, которого нет в стандартных, скачан и работает; без файла VPN не ломается"""
        import base64
        d = RUN + '/www/lists/'; os.makedirs(d, exist_ok=True); P = M.panel; good = P.sub
        entry = lambda n, b: bytes([n * 8 + 2, len(b)]) + b
        open(d + 'their.dat', 'wb').write(entry(1, entry(1, b'TOLKO-TUT') + entry(2, b'\x08\x02' + entry(2, b'direct.example'))) + entry(1, entry(1, b'LISHNIY') + entry(2, b'\x08\x02' + entry(2, b'x.example'))))
        s = json.loads(good)
        for c in s: c['routing']['rules'].insert(1, {'domain': ['geosite:tolko-tut'], **({'balancerTag': 'auto'} if c['routing'].get('balancers') else {'outboundTag': 'proxy'})})
        eq(get('direct.example'), WAN4)
        # Ссылки на файл нет: правило пропущено, остальное работает
        P.sub = json.dumps(s, ensure_ascii=False); refresh(); wait('подписка', lambda: 'tolko-tut' in r('cat /etc/aproxy-roof/sub.json'), 60); state('on', 90); eq((get('vpn.example'), get('direct.example')), (VPN4, WAN4))
        P.routing = 'happ://routing/onadd/' + base64.b64encode(json.dumps({'Name': 'x', 'Geositeurl': 'https://aproxy.net/lists/their.dat'}).encode()).decode()
        refresh(); wait('раздел из подписки', lambda: get('direct.example') == VPN4, 120); state('on', 60); eq(get('vpn.example'), VPN4)
        x = r('ls /usr/share/aproxy-roof/geo'); assert 'roof-_sub-geosite.site.dat' in x, x
        P.sub, P.routing = good, None; refresh(); wait('как было', lambda: get('direct.example') == WAN4, 90); wait('файл удалён', lambda: 'roof-_' not in r('ls /usr/share/aproxy-roof/geo'), 40); own(); through()

    def check_sets():
        import re
        src = open(ROOT + '/package/aproxy-roof/files/www/luci-static/resources/view/aproxy-roof/main.js').read(); src = src[src.index('const SETS = ['):]; src = src[:src.index('\n];')]
        sets = [re.findall(r"'([^']+)'", l) for l in src.split('\n') if l.startswith('\t[')]; assert len(sets) > 15, len(sets)
        own(150, rules=[dict(rule(x[1], *x[2:]), name=x[0]) for x in sets])
        time.sleep(6); state('on', 90)
        wait('все разделы есть', lambda: [x['missing'] + [x['error']] for x in json.loads(r('ubus call aproxy-roof settings'))['stock']] in ([], [[None]], [[None], [None]]), 60)
        go = lambda h: json.loads(r('ubus -t 30 call aproxy-roof route \'{"host":"%s"}\'' % h)).get('name')
        for h, n in (('www.youtube.com', 'YouTube'), ('149.154.167.50', 'Telegram'), ('66.22.200.1', 'Discord'), ('claude.ai', 'ai'), ('mediafilez.forgecdn.net', 'CurseForge'), ('api.oneme.ru', 'gov'), ('www.gosuslugi.ru', 'gov')): eq(go(h), n, h)

    @test
    def ready_sets():
        """готовые наборы: все разделы существуют, конфиг принят, сайты попадают в свой набор"""
        check_sets(); own(rules=[]); through()

    def check_lists():
        d = RUN + '/www/lists/'; open(d + 'sites.txt', 'w').write('# список\n0.0.0.0 vpn.example\n||reklama.example^\n'); open(d + 'nets.txt', 'w').write('45.90.3.2/32\n'); shutil.copy(C + '/geo/geosite.dat', d + 'big.dat')
        u = 'https://aproxy.net/lists/'; L = [{'name': 'sites', 'url': u + 'sites.txt'}, {'name': 'nets', 'url': u + 'nets.txt'}, {'name': 'big', 'url': u + 'big.dat'}, {'name': 'none', 'url': u + 'none.txt'}, {'name': 'many', 'url': u + 'many.dat'}]
        open(d + 'many.dat', 'wb').write(b''.join(b'\n\x07\n\x05' + b'%05d' % i for i in range(30000)))
        info = lambda: {l['name']: l for l in json.loads(r('ubus call aproxy-roof settings'))['lists']}
        t = time.time(); own(120, lists=L, rules=[rule('direct', 'sites'), rule('vpn', 'nets'), rule('vpn', 'big:youtube', 'big:net-takogo')]); measures.append(('загрузка списков, с', round(time.time() - t)))
        l = info(); eq((l['sites']['count'], l['nets']['count'], l['none'].get('error')), (2, 1, 'download')); eq(l['many'].get('error'), 'too_big', 'разделов без предела'); eq(l['big']['missing'], ['NET-TAKOGO']); assert len(l['big']['codes']) > 1000
        wait('список сайтов', lambda: get('vpn.example') == WAN4, 30); eq(get('direct.example'), VPN4, 'список адресов')
        eq(r('ls /usr/share/aproxy-roof/geo | grep roof').split(), ['roof-big.site.dat', 'roof-nets.ip.dat', 'roof-sites.site.dat']); assert int(r('wc -c < /usr/share/aproxy-roof/geo/roof-big.site.dat')) < 50000, 'из файла взято лишнее'
        assert VPN4 in M.panel.from_ip.get('/lists/sites.txt', []), ('загрузка мимо VPN', M.panel.from_ip.get('/lists/sites.txt'))
        # Список прежний: ядро не перезапускается
        core = lambda: r('pidof xray sing-box', False).stdout.split()
        was = core(); eq(json.loads(r('ubus call aproxy-roof update_lists'))['ok'], True); wait('обновлено', lambda: not st()['loading'], 90); time.sleep(12); eq(core(), was, 'ядро перезапущено зря')
        # Список изменился
        open(d + 'sites.txt', 'w').write('drugoy.example\n'); eq(json.loads(r('ubus call aproxy-roof update_lists'))['ok'], True); wait('новый список', lambda: not st()['loading'], 90); wait('правило снято', lambda: get('vpn.example') == VPN4, 40)
        own(lists=[], rules=[]); wait('файлы удалены', lambda: not r('ls /usr/share/aproxy-roof/geo | grep roof', False).stdout, 20); through()

    @test
    def own_lists():
        """списки по ссылке: текст, адреса, geosite.dat; недоступный не мешает; обновление и удаление"""
        check_lists()

    @test
    def on_fail():
        """закрыть интернет, если VPN не работает: дом закрыт вместе с DNS, устройство без VPN открыто; ICMP и правила при работающем VPN"""
        open_ = lambda h='direct.example': home(f'curl -4 -s -m 4 http://{h}/', False).stdout.strip()
        own(on_fail='block'); through(); eq(st()['blocked'], False); M.vpn.stop()
        try:
            wait('серверы пропали', lambda: st()['state'] == 'direct', 90); eq(st()['blocked'], True); eq(open_(), '', 'интернет открыт'); eq(home('curl -4 -s -m 4 http://45.90.3.2/', False).stdout, '', 'по адресу открыт')
            r('fw4 -q reload; nft delete table inet block_aproxy-roof'); wait('запрет вернулся', lambda: r('nft list table inet block_aproxy-roof >/dev/null 2>&1', False).returncode == 0, 40); eq(open_(), '')
            r('killall -9 ucode', False); time.sleep(12); eq(open_(), '', 'служба упала')
            mac = home("cat /sys/class/net/$(ip route show default | sed 's/.*dev //;s/ .*//')/address").strip(); settings(skip=[mac]); wait('устройство без VPN', lambda: open_() == WAN4, 30); settings(skip=[]); wait('снова закрыто', lambda: open_() == '', 30)
        finally: M.vpn.start()
        state('on', 150); wait('VPN вернулся', lambda: get('vpn.example') == VPN4, 30); through()
        r("ubus call aproxy-roof set_enabled '{\"enabled\":false}'"); wait('выключенный не закрывает', lambda: open_() == WAN4, 20); r("ubus call aproxy-roof set_enabled '{\"enabled\":true}'"); state('on', 60)
        own(on_fail='direct'); assert r('nft list table inet block_aproxy-roof 2>/dev/null', False).returncode; through()

    def route_of(host): x = json.loads(r('ubus call aproxy-roof route ' + shlex.quote(json.dumps({'host': host})))); return x.get('route'), x.get('via')
    def check_reserve():
        own(on_fail='direct', rules=[rule('block', 'direct.example'), rule('vpn', 'vpn.example', on_fail='block'), rule('vpn', 'www.gstatic.com')])
        eq([get('vpn.example'), get('www.gstatic.com'), blocked('direct.example')], [VPN4, VPN4, True])
        # Всё это время сайт с «закрыть» не должен открыться напрямую
        home(f'rm -f {RUN}/leak; (while [ ! -e {RUN}/leak.stop ]; do curl -4 -s -m 3 http://vpn.example/ >> {RUN}/leak; echo >> {RUN}/leak; sleep 0.3; done; rm {RUN}/leak.stop) >/dev/null 2>&1 &'); M.vpn.stop(); t = time.time()
        try:
            wait('запасной конфиг', lambda: st()['rules'], 120); measures.append(('серверы пропали: до запасного конфига, с', round(time.time() - t))); eq(st()['state'], 'direct')
            wait('без VPN', lambda: get('www.gstatic.com') == WAN4, 30); eq([blocked('vpn.example'), blocked('direct.example')], [True, True]); eq([route_of(x)[0] for x in ('vpn.example', 'direct.example', 'www.gstatic.com')], ['block', 'block', 'provider'])
            refresh(); wait('подписка скачалась без VPN', lambda: json.loads(r('ubus call aproxy-roof status'))['sub_at'] >= t - 5, 30)
        finally: M.vpn.start()
        state('on', 150); wait('VPN вернулся', lambda: get('vpn.example') == VPN4 and get('www.gstatic.com') == VPN4, 30); home(f'touch {RUN}/leak.stop'); time.sleep(4)
        eq(set(open(RUN + '/leak').read().split()), {VPN4}, 'сайт с «закрыть»')
        own(on_fail='block', rules=[rule('vpn', 'vpn.example', on_fail='provider')]); eq(home('curl -4 -s -m 5 http://45.90.3.1/').strip(), VPN4); M.vpn.stop()
        try: wait('запасной конфиг', lambda: st()['rules'], 120); wait('правило открыто', lambda: get('vpn.example') == WAN4, 30); eq(home('curl -4 -s -m 5 http://45.90.3.1/', False).stdout, '', 'остальное закрыто'); eq(get('direct.example'), WAN4, 'прямой сайт из подписки')
        finally: M.vpn.start()
        state('on', 150); own(on_fail='direct', rules=[]); through()

    @test
    def reserve():
        """VPN не отвечает: правила действуют, у каждого свой запасной путь; «закрыть» не открывается ни на миг"""
        eq(settings(rules=[rule('vpn', 'a.example', on_fail='x')])['ok'], False); check_reserve()

    @test
    def failover():
        """выбранный сервер замолчал: пока другой, потом возврат; замирает: тоже другой; «не заменять»: ждём его"""
        one = '45.90.1.11'; choose = lambda n: json.loads(r('ubus call aproxy-roof choose ' + shlex.quote(json.dumps({'name': n}, ensure_ascii=False))))
        eq(choose('Sweden 🇸🇪'), {'ok': True}); time.sleep(2); state('on', 60); checked()
        M.vpn.p[one].kill(); M.vpn.p[one].wait(); t = time.time(); state('direct', 90); wait('другой сервер', lambda: (lambda s: s['state'] == 'on' and s['current'] == '')(st()), 120); measures.append(('сервер замолчал: до другого, с', round(time.time() - t))); eq(st()['server'], 'Sweden 🇸🇪'); through()
        M.vpn.start(one); wait('возврат', lambda: (lambda s: s['state'] == 'on' and s['current'] is None)(st()), 420, 2); through()
        settings(keep=True); M.vpn.p[one].kill(); M.vpn.p[one].wait(); state('direct', 90); time.sleep(40); eq((st()['state'], st()['current']), ('direct', None)); M.vpn.start(one); state('on', 90); own(keep=False)
        M.vpn.p[one].kill(); M.vpn.p[one].wait(); M.vpn.start('45.90.1.21'); f = M.fake.Freeze(one, '45.90.1.21', 92000)
        try: r('ubus call aproxy-roof restart_xray'); wait('от замирающего ушли', lambda: (lambda s: s['state'] == 'on' and s['current'] == '')(st()), 180); time.sleep(60); eq((st()['state'], st()['current']), ('on', '')); through()
        finally: f.stop(); M.vpn.p['45.90.1.21'].kill(); M.vpn.start(one)
        choose(''); time.sleep(2); state('on', 60); through()

    @test
    def blink():
        """сервер замолчал и сразу ответил, пока готовился запасной конфиг: остаёмся на VPN, ядро не трогаем"""
        one = '45.90.1.11'; f = '/usr/share/aproxy-roof/prepare.uc'; seen = lambda: r('logread').count('no response, reconnecting')
        eq(json.loads(r('ubus call aproxy-roof choose ' + shlex.quote(json.dumps({'name': 'Sweden 🇸🇪'}, ensure_ascii=False)))), {'ok': True}); time.sleep(2); state('on', 60); own(on_fail='direct', rules=[rule('vpn', 'vpn.example')]); time.sleep(62)
        r(f"cp {f} /tmp/prepare.orig; sed -i \"/aproxy-roof.engine';$/a system('sleep 15');\" {f}"); assert "system('sleep 15')" in r(f'cat {f}')
        p, n = pid(), seen()
        try:
            M.vpn.p[one].kill(); M.vpn.p[one].wait()
            try: wait('сервер замолчал', lambda: seen() > n, 90)
            finally: M.vpn.start(one)
            time.sleep(40); s = st(); eq((s['state'], s['rules'], get('vpn.example')), ('on', False, VPN4)); eq(pid(), p, 'перезапуск без причины')
        finally: r(f'cp /tmp/prepare.orig {f}; rm /tmp/prepare.orig')
        r('ubus call aproxy-roof choose \'{"name":""}\''); time.sleep(2); state('on', 60); own(on_fail='direct', rules=[]); through()

    @test
    def shut():
        """VPN выключен кнопкой: сайты с «закрыть» закрыты и ни разу не открылись напрямую, остальное у провайдера"""
        turn = lambda on: r("ubus call aproxy-roof set_enabled '%s'" % json.dumps({'enabled': on})); log = f'{RUN}/leak2'
        rules = [rule('provider', 'direct.example'), rule('vpn', 'vpn.example'), rule('vpn', 'www.gstatic.com', on_fail='provider')]
        for fail, rs in (('block', rules), ('direct', [rules[0], {**rules[1], 'on_fail': 'block'}, rules[2]])):
            own(on_fail=fail, rules=rs); eq(get('vpn.example'), VPN4)
            home(f'rm -f {log}; (while [ ! -e {log}.stop ]; do curl -4 -s -m 3 http://vpn.example/ >> {log}; echo >> {log}; sleep 0.2; done; rm {log}.stop) >/dev/null 2>&1 &')
            turn(False); wait('остальное открыто', lambda: home('curl -4 -s -m 4 http://www.gstatic.com/', False).stdout.strip() == WAN4, 60); time.sleep(3)
            s = st(); eq((s['state'], s['shut'], s['blocked'], get('direct.example'), home('curl -4 -s -m 5 http://45.90.3.1/').strip(), blocked('vpn.example')), ('off', True, False, WAN4, WAN4, True)); eq(route_of('vpn.example')[0], 'block')
            p = pid(); time.sleep(25); eq(pid(), p, 'перезапуск без причины'); r(f'kill -9 $(pidof xray)', False); time.sleep(1); wait('ядро поднялось', lambda: pid() not in ('', p), 60); wait('остальное открыто', lambda: home('curl -4 -s -m 4 http://direct.example/', False).stdout.strip() == WAN4, 40); eq(blocked('vpn.example'), True)
            turn(True); state('on', 90); turn(False); time.sleep(1); turn(True); time.sleep(12); state('on', 90); wait('VPN', lambda: home('curl -4 -s -m 4 http://vpn.example/', False).stdout.strip() == VPN4, 30); time.sleep(2)
            home(f'touch {log}.stop'); time.sleep(4); eq(set(open(log).read().split()), {VPN4}, 'сайт с «закрыть»')
        turn(False); time.sleep(3); eq(settings(on_fail='direct', rules=[]), {'ok': True}); wait('всё напрямую', lambda: home('curl -4 -s -m 4 http://vpn.example/', False).stdout.strip() == WAN4, 30); eq((st()['shut'], pid()), (False, ''))
        turn(True); state('on', 90); through()

    @test
    def redial():
        """провайдер переподключил с новым адресом: ядро перезапущено сразу, а не после проверок"""
        p = pid(); r('uci set network.wan.ipaddr=45.90.0.3; uci commit network; service network reload', False); t = time.time()
        try: wait('перезапуск', lambda: pid() not in ('', p), 40); state('on', 60); eq(get('vpn.example'), VPN4); eq(get('direct.example'), '45.90.0.3'); assert 'uplink: reconnected' in r('logread'); measures.append(('новый адрес: до VPN, с', round(time.time() - t)))
        finally: r('uci set network.wan.ipaddr=45.90.0.2; uci commit network; service network reload', False); time.sleep(8); state('on', 60)
        wait('прежний адрес', lambda: get('direct.example') == WAN4, 30); p = pid(); time.sleep(20); eq(pid(), p, 'перезапуск без причины')

    @test
    def offload():
        """закрыть интернет при flow offloading: начатое напрямую обрывается"""
        r("uci set firewall.@defaults[0].flow_offloading=1; uci commit firewall; fw4 -q reload"); assert 'flowtable' in r('nft list flowtables'), 'offloading не включился'
        r("ubus call aproxy-roof set_enabled '{\"enabled\":false}'"); wait('напрямую', lambda: get('direct.example') == WAN4, 30)
        try:
            home('rm -f /tmp/off.rc; (curl -4 -s --limit-rate 300k -o /dev/null http://direct.example/big100; echo $? > /tmp/off.rc) >/dev/null 2>&1 &'); time.sleep(6)
            assert 'OFFLOAD' in r('cat /proc/net/nf_conntrack'), 'соединение не ускорено'
            eq(settings(on_fail='block'), {'ok': True}); r("ubus call aproxy-roof set_enabled '{\"enabled\":true}'"); state('on', 90); time.sleep(5)
            assert home('cat /tmp/off.rc', False).stdout.strip() not in ('', '0'), 'начатое напрямую идёт мимо запрета'; through()
        finally: home('pkill -f big100', False); r("uci delete firewall.@defaults[0].flow_offloading; uci commit firewall; fw4 -q reload"); r("ubus call aproxy-roof set_enabled '{\"enabled\":true}'")
        own(on_fail='direct'); through()

    @test
    def exclude():
        """исключение из автовыбора: сервера нет в автовыборе, вручную он работает; ошибка в шаблоне отклонена; журнал"""
        eq(settings(exclude='(')['error'], 'exclude'); own(exclude='SWEDEN|hy2'); s = json.loads(r('ubus call aproxy-roof settings')); eq([n.split(' ')[0] for n in s['excluded']], ['Germany', 'Sweden', 'Finland'])
        assert 'aproxy-roof-skip:' in r('cat /var/run/aproxy-roof/xray.json'); through(); own(exclude=''); assert 'aproxy-roof-skip:' not in r('cat /var/run/aproxy-roof/xray.json')
        l = json.loads(r('ubus call aproxy-roof log'))['lines']; assert any('LAN traffic: VPN' in x['text'] for x in l) and l[0]['at'] >= l[-1]['at'], l[:3]

    @test
    def devices():
        """устройство без VPN: сразу мимо, остальное через VPN, неверный MAC отклонён"""
        mac = home("cat /sys/class/net/$(ip route show default | sed 's/.*dev //;s/ .*//')/address").strip()
        through(); assert mac in [d['mac'] for d in json.loads(r('ubus call aproxy-roof settings'))['devices']], 'устройства нет в списке'
        eq(settings(skip=['не мак'])['ok'], False)
        own(skip=[mac.upper()]); wait('мимо VPN', lambda: get('vpn.example') == WAN4, 30); eq(get('direct.example'), WAN4)
        own(skip=['02:00:00:00:00:77'], rules=[]); wait('чужое устройство не мешает', lambda: get('vpn.example') == VPN4, 30)
        pid = r('pidof xray').strip(); own(skip=[]); through(); eq(r('pidof xray').strip(), pid, 'Xray перезапускался зря'); eq(r('uci -q get aproxy-roof.main.skip_device', False).stdout, '')

    def check_via():
        r('ip link show exit >/dev/null 2>&1 || ifup exit', False); own(via='exit'); wait('прямой через WireGuard', lambda: get('direct.example') == '10.77.0.2', 40); eq(get('vpn.example'), VPN4); eq(udp('45.90.3.2'), '10.77.0.2', 'UDP'); eq(st()['via_ok'], True)
        def servers():   # адреса, с которых роутер ходит к серверам VPN
            r('conntrack -F 2>/dev/null', False); eq(get('vpn.example'), VPN4); time.sleep(1)
            return set(re.findall(r'src=(\S+) dst=45\.90\.1\.1[01] ', r('conntrack -L 2>/dev/null', False).stdout))
        seen = []
        try: wait('серверы VPN через WireGuard', lambda: (seen.append(servers()), seen[-1] == {'10.77.0.2'})[1], 60)
        except AssertionError as e: raise AssertionError(f'{e}: {seen[-3:]}')
        eq(home('curl -4 -s -m 5 -o /dev/null -w "%{http_code}" http://192.168.1.1/').strip(), '200', 'LuCI')
        # Устройство без VPN через прямой маршрут
        mac = home("cat /sys/class/net/$(ip route show default | sed 's/.*dev //;s/ .*//')/address").strip()
        own(skip_via=[mac], on_fail='block'); wait('устройство через WireGuard', lambda: get('vpn.example') == '10.77.0.2' and get('direct.example') == '10.77.0.2', 30); eq(udp('45.90.3.2'), '10.77.0.2', 'UDP устройства'); eq(home('curl -4 -s -m 5 -o /dev/null -w "%{http_code}" http://192.168.1.1/').strip(), '200', 'LuCI')
        r('fw4 -q reload'); eq(get('vpn.example'), '10.77.0.2', 'после fw4 reload'); r('ifdown exit'); wait('интерфейса нет: устройство через провайдера', lambda: get('vpn.example') == WAN4, 60); r('ifup exit'); wait('снова через WireGuard', lambda: get('vpn.example') == '10.77.0.2', 60)
        own(skip=[mac], skip_via=[]); wait('через провайдера', lambda: get('vpn.example') == WAN4, 30); eq(r('nft list tables | grep -c via_', False).stdout.strip(), '0', 'таблица осталась')
        own(skip=[], on_fail='direct'); wait('снова VPN', lambda: get('vpn.example') == VPN4, 30)
        # Запасное подключение на время обрыва
        own(on_fail='via:exit'); eq(get('vpn.example'), VPN4); M.vpn.stop()
        try:
            wait('через запасное', lambda: st()['spare'] == 'exit' and get('direct.example') == '10.77.0.2' and get('vpn.example') == '10.77.0.2', 90); eq(st()['blocked'], False); eq(udp('45.90.3.2'), '10.77.0.2', 'UDP через запасное')
            r('fw4 -q reload'); eq(get('direct.example'), '10.77.0.2', 'после fw4 reload'); r('ifdown exit'); wait('запасное выключено: закрыто', lambda: st()['blocked'], 40); eq(home('curl -4 -s -m 4 http://45.90.3.2/', False).stdout, '', 'открыто мимо VPN')
            r('ifup exit'); wait('запасное вернулось', lambda: get('direct.example') == '10.77.0.2', 60)
        finally: M.vpn.start(); r('ifup exit', False)
        state('on', 150); own(on_fail='direct'); eq(r('ip rule | grep -c "lookup 893"', False).stdout.strip(), '0', 'правило осталось'); eq(settings(on_fail='via:нет')['error'], 'other'); wait('прямой через WireGuard', lambda: get('direct.example') == '10.77.0.2', 60)
        # То же с правилами: ядро работает и само делит трафик
        own(on_fail='via:exit', rules=[rule('vpn', 'vpn.example'), rule('provider', 'direct.example')]); eq(get('vpn.example'), VPN4); M.vpn.stop()
        try:
            wait('запасной конфиг', lambda: st()['rules'], 120); wait('VPN через запасное', lambda: get('vpn.example') == '10.77.0.2', 30); eq(get('direct.example'), WAN4, 'правило'); eq(route_of('vpn.example'), ('direct', 'exit'))
            r('ifdown exit'); wait('запасного нет: закрыто', lambda: blocked('vpn.example') and get('direct.example') == WAN4 and blocked('vpn.example'), 60); r('ifup exit'); wait('запасное вернулось', lambda: get('vpn.example') == '10.77.0.2', 60)
        finally: M.vpn.start(); r('ifup exit', False)
        state('on', 150); own(on_fail='direct', rules=[]); eq(r('ip rule | grep -c "lookup 893"', False).stdout.strip(), '0', 'правило осталось')
        # Туннель замолчал
        M.sh('ip link set wgx down'); t = time.time(); wait('запасной путь', lambda: get('direct.example') == WAN4 and get('vpn.example') == VPN4, 90); measures.append(('интерфейс замолчал: до связи через провайдера, с', round(time.time() - t))); eq(st()['via_ok'], False)
        M.sh('ip link set wgx up'); wait('вернулся', lambda: get('direct.example') == '10.77.0.2', 90); wait('VPN', lambda: get('vpn.example') == VPN4, 40)
        # Правило мимо прямого маршрута и запасной порт
        own(rules=[rule('provider', 'direct.example')], ports=[51820, 51821]); wait('через провайдера', lambda: get('direct.example') == WAN4, 30); eq(udp('45.90.3.2'), '10.77.0.2', 'остальное через интерфейс'); eq(st()['via_ok'], True)
        eq(settings(ports=[0]).get('error'), 'ports'); own(rules=[], ports=[51820, 51821]); wait('снова через интерфейс', lambda: get('direct.example') == '10.77.0.2', 30)
        block = lambda p: M.sh(f'nft -f - <<E\ntable inet wgp\ndelete table inet wgp\ntable inet wgp {{\nchain a {{ type filter hook prerouting priority raw; udp dport {p} drop; }}\nchain b {{ type nat hook prerouting priority dstnat; udp dport 51821 redirect to :51820; }}\nchain c {{ type filter hook output priority filter; udp sport 51820 ct direction original drop; }}\n}}\nE')
        block(51820); t = time.time(); wait('порт закрылся', lambda: ':51821' in r('wg show exit endpoints'), 240); wait('другой порт', lambda: get('direct.example') == '10.77.0.2', 120); measures.append(('порт сервера закрылся: до связи через другой, с', round(time.time() - t)))
        block(51821); wait('прежний порт', lambda: ':51820' in r('wg show exit endpoints') and get('direct.example') == '10.77.0.2', 300)
        M.sh('nft delete table inet wgp')
        r('ifdown exit'); wait('интерфейс выключен', lambda: get('direct.example') == WAN4 and get('vpn.example') == VPN4, 60); r('ifup exit'); wait('включён', lambda: get('direct.example') == '10.77.0.2', 60); r('ifup exit'); time.sleep(12); wait('перезапущен', lambda: get('direct.example') == '10.77.0.2', 30)
        r("ubus call aproxy-roof set_enabled '{\"enabled\":false}'"); state('off', 10); direct_ok(); eq(r('ip rule | grep -c "lookup 892"', False).stdout.strip(), '0', 'правила остались'); r("ubus call aproxy-roof set_enabled '{\"enabled\":true}'"); state('on', 60)
        own(via='', ports=[]); wait('обычный интернет', lambda: get('direct.example') == WAN4, 30); through()

    @test
    def via():
        """прямой маршрут через WireGuard: и сайты, и серверы VPN; замолчал или выключен: через провайдера"""
        eq(tunnel('x').get('error'), 'conf'); a, b = wg('genkey'), wg('genkey'); pub = lambda k: wg('pubkey', inp=k)
        open(RUN + '/wg.key', 'w').write(a); wg('set', 'wgx', 'listen-port', '51820', 'private-key', RUN + '/wg.key', 'peer', pub(b), 'allowed-ips', '10.77.0.2/32'); M.sh('ip link set wgx up')
        r(f'uci batch <<E\nset network.exit=interface\nset network.exit.proto=wireguard\nset network.exit.private_key={b}\nadd_list network.exit.addresses=10.77.0.2/24\nset network.peer=wireguard_exit\nset network.peer.public_key={pub(a)}\nset network.peer.endpoint_host=45.90.0.1\nset network.peer.endpoint_port=51820\nset network.peer.allowed_ips=0.0.0.0/0\nset network.peer.route_allowed_ips=0\ncommit network\nE')
        eq(tunnel(WGCONF.format(b=b, a=pub(a))), {'ok': True, 'installing': 'wg'}); eq(tunnel('x')['error'], 'busy'); wait('поддержка поставилась сама', lambda: (json.loads(r('ubus call aproxy-roof settings'))['part'] or {}).get('tunnel') == 'apr_wg0', 120); state('on', 90);
        eq(tunnel(WGCONF.format(b=b, a=pub(a))), {'ok': True, 'name': 'apr_wg0'}); wait('туннель', lambda: any(i['name'] == 'apr_wg0' and i['up'] for i in json.loads(r('ubus call aproxy-roof settings'))['interfaces']), 30)
        own(via='apr_wg0'); wait('прямой через apr_wg0', lambda: get('direct.example') == '10.77.0.2', 40); assert b not in r('ubus call aproxy-roof settings; logread'), 'ключ виден'
        eq(json.loads(r("ubus call aproxy-roof del_tunnel '{\"name\":\"apr_wg0\"}'")), {'ok': True}); wait('обычный интернет', lambda: get('direct.example') == WAN4, 40); assert 'apr_wg0' not in r('uci show network; uci show aproxy-roof')
        r('service network restart', False); wait('интерфейс', lambda: 'exit' in r('ip -br addr'), 40); state('on', 90)
        try: check_via()
        finally: settings(via='')

    @test
    def dnscrypt():
        """DNS прямых сайтов через dnscrypt-proxy2; замолчал: через провайдера"""
        # Вместо самой программы второй dnsmasq на её адресе с подменённым ответом
        r("mkdir -p /etc/dnscrypt-proxy2; echo \"listen_addresses = ['127.0.0.53:53']\" > /etc/dnscrypt-proxy2/dnscrypt-proxy.toml; dnsmasq -C /dev/null -p 53 -a 127.0.0.53 -z -h -R -A /direct.example/45.90.3.1 -x /tmp/crypt.pid")
        ask = lambda: (r('killall -HUP dnsmasq', False), home('dig +short @192.168.1.1 direct.example').strip())[1]
        eq(ask(), '45.90.3.2'); own(dns='dnscrypt'); wait('ответ dnscrypt', lambda: ask() == '45.90.3.1', 40); eq(get('vpn.example'), VPN4)
        r('kill $(cat /tmp/crypt.pid)'); wait('запасной DNS', lambda: ask() == '45.90.3.2', 40); eq(st()['state'], 'on')
        own(dns='provider'); r('rm -rf /etc/dnscrypt-proxy2'); through()
        own(120, dns='dnscrypt'); wait('поставился сам', lambda: r('ls /usr/sbin/dnscrypt-proxy; pidof dnscrypt-proxy'), 120); eq(json.loads(r('ubus call aproxy-roof settings'))['dnscrypt'], True); eq(r("grep -c '^server_names.*quad9.*cloudflare.*google' /etc/dnscrypt-proxy2/dnscrypt-proxy.toml; sleep 5; pidof dnscrypt-proxy | wc -w").split(), ['1', '1'], 'список серверов'); own(dns='provider'); r('apk del dnscrypt-proxy2'); through()

    @test
    def ads():
        """два настоящих списка рекламы, сотни тысяч сайтов"""
        if os.environ.get('MEM', '256') == '256' or not os.path.exists(C + '/ads/big1.txt'): return   # только MEM=1024
        for n in ('big1', 'big2'): shutil.copy(f'{C}/ads/{n}.txt', RUN + '/www/lists/')
        open(RUN + '/www/lists/big1.txt', 'a').write('direct.example\n'); u = 'https://aproxy.net/lists/'; t = time.time()
        own(300, lists=[{'name': n, 'url': f'{u}{n}.txt'} for n in ('big1', 'big2')], rules=[rule('block', 'big1', 'big2')]); measures.append(('реклама: загрузка, с', round(time.time() - t)))
        l = {x['name']: x for x in json.loads(r('ubus call aproxy-roof settings'))['lists']}; measures.append(('реклама: записей', [x.get('count') or x.get('error') for x in l.values()])); assert l['big1']['count'] > 100000 and not l['big2'].get('error'), l
        wait('реклама закрыта', lambda: blocked('direct.example'), 60); eq(get('vpn.example'), VPN4); measures.append(('реклама: Xray, МБ RSS', round(rss('xray run'), 1))); measures.append(('реклама: файлы, КБ', r('du -k /usr/share/aproxy-roof/geo | tail -1').split()[0]))
        own(lists=[], rules=[]); wait('открыто', lambda: not blocked('direct.example'), 60); through()

    @test
    def singbox():
        """ядро sing-box: установка, те же правила, списки, прямой маршрут и проверка серверов; возврат на Xray"""
        own(rules=[], lists=[], rest='sub'); through()
        if ARCH == 'x86_64':   # на диске стенда мало места
            eq(settings(engine='sing-box'), {'ok': True}); wait('отказ', lambda: json.loads(r('ubus call aproxy-roof settings'))['singbox'].get('error') == 'no_space', 60); through(); eq(st()['engine'], 'xray')
        M.panel.router_vm.disk(RUN + '/extra.img'); wait('диск', lambda: r('ls /dev/vdb'), 20); r('mkdir -p /usr/lib/aproxy-roof/core; mount /dev/vdb /usr/lib/aproxy-roof/core')
        t = time.time(); eq(settings(engine='sing-box'), {'ok': True}); r("ubus call aproxy-roof update_lists '{\"core\":true}'", False); wait('sing-box работает', lambda: st()['engine'] == 'sing-box' and st()['state'] == 'on' and not st()['loading'] and not st()['switching'], 300); measures.append(('установка sing-box, с', round(time.time() - t)))
        wait('VPN через sing-box', lambda: get('vpn.example') == VPN4, 60); state('on', 60); through(); eq(udp('45.90.3.1'), VPN4, 'UDP'); eq(udp('45.90.3.2'), WAN4, 'UDP напрямую'); eq(quic('45.90.3.2', 'direct.example'), WAN4, 'QUIC'); eq(r('pidof xray', False).stdout, '', 'Xray остался'); eq(r('ls -ld /proc/$(pidof sing-box)').split()[2], 'aproxy-roof', 'не от root')
        measures.append(('sing-box в работе, МБ RSS', round(rss('sing-box run'), 1))); measures.append(('sing-box: свободно памяти, МБ', free_mem()))
        r('killall -HUP dnsmasq'); time.sleep(6); t = time.time(); eq(home('dig +short @192.168.1.1 vpn.example').strip(), '45.90.3.1', 'DNS'); eq(home('dig +short @8.8.8.8 vpn.example').strip(), '45.90.3.1', 'чужой DNS'); eq(M.dns.asked('vpn.example', t, '45.90.0.1'), [], 'провайдер видел запрос'); eq(home('dig +short @192.168.1.1 direct.example').strip(), '45.90.3.2'); assert M.dns.asked('direct.example', t, '45.90.0.1'), 'прямое имя спросили не у провайдера'
        eq(udp('2a0f:9000:3::1', 6), '2a0f:9000:9::9', 'IPv6')
        r("ubus call aproxy-roof test '{\"kind\":\"ping\",\"names\":[]}'"); wait('проверка', lambda: not st()['testing'], 60); x = json.loads(r('ubus call aproxy-roof servers'))['results']; assert x['Sweden 🇸🇪']['delay'] > 0 and x['Finland HY2 🇫🇮']['delay'] == 0, x
        check_rules(); check_sets(); check_lists(); check_reserve()
        if r('uci -q get network.exit', False).stdout: check_via()
        def opens():
            try: return get('direct.example') == WAN4 and get('vpn.example') == WAN4
            except RuntimeError: return False   # соединение в миг падения обрывается
        r('kill -9 $(pidof sing-box)'); t = time.time(); wait('напрямую после падения sing-box', opens, 5, .2); measures.append(('sing-box упал: сайты открылись напрямую, с', round(time.time() - t, 1))); state('on', 60); through()
        r('service aproxy-roof restart'); time.sleep(3); state('on', 60); eq(st()['engine'], 'sing-box'); through()
        own(engine='xray'); wait('Xray', lambda: st()['engine'] == 'xray' and pid(), 40); through(); eq(r('pidof sing-box', False).stdout, '', 'sing-box остался')
        r('umount /usr/lib/aproxy-roof/core', False)

    @test
    def logs():
        """журнал: записи Xray и sing-box, уровень меняется, ссылки и ключей нет"""
        eq(json.loads(r("ubus call aproxy-roof set_log '{\"level\":\"x\"}'"))['ok'], False)
        for e in ('xray', 'sing-box'):
            if e == 'sing-box' and r('test -x /usr/lib/aproxy-roof/core/sing-box', False).returncode: continue
            own(engine=e); r("ubus call aproxy-roof set_log '{\"level\":\"info\"}'"); time.sleep(3); state('on', 60); through()
            l = json.loads(r('ubus call aproxy-roof log')); eq(l['level'], 'info'); assert any(x['from'] == e and 'vpn.example' in x['text'] for x in l['lines']), [x for x in l['lines'] if x['from'] == e][:5] or r('logread -t | tail -n 12'); assert M.panel.token not in str(l) and M.UUID not in str(l), 'секрет в журнале'
            r("ubus call aproxy-roof set_log '{\"level\":\"warning\"}'")
        own(engine='xray')

    @test
    def speed():
        """скорость через перехват и память под нагрузкой"""
        for name, host in (('напрямую через перехват', 'direct.example'), ('через сервер (Vision)', 'vpn.example')):
            v = float(home(f'curl -s -o /dev/null -w "%{{speed_download}}" http://{host}/big400', timeout=90)); measures.append((name + ', Мбит/с', round(v * 8 / 1e6)))
        home('for i in $(seq 40); do curl -s -o /dev/null http://vpn.example/big20 & done; wait', timeout=120)
        measures.append(('Xray после 40 загрузок сразу, МБ RSS', round(rss('^/usr/bin/xray run'), 1))); measures.append(('свободно памяти под нагрузкой, МБ', free_mem()))

    @test
    def crash():
        """Xray упал: сразу напрямую, потом сам поднялся; завис: тоже напрямую"""
        # Запрос DNS сразу после падения
        r('killall -HUP dnsmasq; kill -9 $(pidof xray)'); t = time.time(); direct_ok(); measures.append(('Xray упал: имя открылось напрямую, с', round(time.time() - t, 1))); eq(udp('45.90.3.1'), WAN4, 'UDP')
        assert 'table inet aproxy-roof' not in r('nft list tables'); state('on', 60); through()
        r('kill -STOP $(pidof xray)'); t = time.time(); state('direct', 90); measures.append(('Xray завис: до прямого интернета, с', round(time.time() - t)))
        direct_ok(); r('kill -CONT $(pidof xray)'); state('on', 60); through()

    @test
    def daemon():
        """службу убили, сеть и файрвол перезапустили: всё возвращается само"""
        r('kill -9 $(pidof ucode)'); time.sleep(7); state('on', 60); through()
        r('fw4 reload; service network restart', False, 60); time.sleep(8); state('on', 90); wait('трафик', lambda: get('vpn.example') == VPN4, 60)

    @test
    def lost():
        """серверы недоступны: дом напрямую, вернулись: снова через VPN"""
        M.vpn.stop(); t = time.time(); state('direct', 90); measures.append(('серверы пропали: до прямого интернета, с', round(time.time() - t))); direct_ok()
        M.vpn.start(); state('on', 90); through()
        # Отказ во время большой проверки
        r('ubus call aproxy-roof restart_xray'); time.sleep(1); state('on', 60); M.vpn.stop(); state('direct', 90); time.sleep(15); M.vpn.start(); state('on', 60); through()
        # У провайдера не задан DNS
        r('uci delete network.wan.dns; uci commit network; service network reload', False); time.sleep(8 * SLOW); state('on', 120); M.vpn.stop(); state('direct', 120)
        r('uci add_list network.wan.dns=45.90.0.1; uci commit network; service network reload', False); time.sleep(5); M.vpn.start(); state('on', 120); wait('трафик', lambda: get('vpn.example') == VPN4, 60)

    @test
    def moved():
        """серверы переехали: адрес узнан заново; подписка, выданная раньше запуска сервера, потом принята"""
        import fake
        good = M.panel.sub; M.panel.sub = subscription(M.vpn.pub, server='n1.example').replace('Авто', 'Переезд'); refresh(); wait('подписка', lambda: 'Переезд' in r('cat /etc/aproxy-roof/sub.json'), 90); state('on', 60)
        M.vpn.stop(); old = fake.A['n1.example']; fake.A['n1.example'] = ('45.90.1.20', None); M.vpn.start('45.90.1.20'); t = time.time(); state('direct', 90); state('on', 240)
        measures.append(('сервер сменил адрес: VPN вернулся через, с', round(time.time() - t))); through()
        M.panel.sub = subscription(M.vpn.pub, server='45.90.1.21').replace('Авто', 'Рано'); refresh(); wait('отказ', lambda: r('ls /var/run/aproxy-roof/sub.bad', False).stdout, 150); assert 'Рано' not in r('cat /etc/aproxy-roof/sub.json')
        state('on', 90); M.vpn.start('45.90.1.21'); refresh(); wait('принята', lambda: 'Рано' in r('cat /etc/aproxy-roof/sub.json'), 120); state('on', 60); through()
        fake.A['n1.example'] = old; M.vpn.stop(); M.vpn.start(); M.panel.sub = good; refresh(); wait('возврат', lambda: 'Авто' in r('cat /etc/aproxy-roof/sub.json'), 240); state('on', 120); through()

    @test
    def networks():
        """вторую домашнюю сеть добавили на ходу: она тоже идёт через VPN"""
        seen = lambda: r('nft list chain inet aproxy-roof lan', False).stdout
        r('uci batch <<E\nset network.guestdev=device\nset network.guestdev.type=bridge\nset network.guestdev.name=guest0\nset network.guestdev.bridge_empty=1\nset network.guest=interface\nset network.guest.device=guest0\nset network.guest.proto=static\nset network.guest.ipaddr=192.168.9.1/24\nadd_list aproxy-roof.main.network=guest\ncommit\nE\nservice network reload; service aproxy-roof reload', False)
        wait('гостевая сеть перехвачена', lambda: 'guest0' in seen(), 40); state('on', 60); through()
        r('uci delete network.guest; uci delete network.guestdev; uci del_list aproxy-roof.main.network=guest; uci commit; service network reload; service aproxy-roof reload', False)
        wait('гостевой сети больше нет', lambda: seen() and 'guest0' not in seen(), 40); state('on', 60); through()
    @test
    def panel():
        """панель недоступна, места заняты, подписка кончилась, ссылку сменили: напрямую и причина на странице"""
        C = M.panel; C.panel = 'off'; refresh(); time.sleep(3); eq(st()['state'], 'on')
        hw = r('cat /etc/aproxy-roof/hwid'); r('sync; reboot', False); time.sleep(8); C.router_vm.ready(); state('on', 120); through(); eq(r('cat /etc/aproxy-roof/hwid'), hw, 'номер устройства')
        C.panel = 'expired'; refresh(); state('expired', 20); direct_ok(); eq(r('pidof xray', False).stdout, '', 'Xray выключен')
        C.panel = 'active'; refresh(); state('on', 60); through()
        C.hwids = {'phone', 'tablet'}; refresh(); state('places', 20); direct_ok(); C.hwids = {'phone'}; refresh(); state('on', 60); through()
        C.token = 'secret-link-2'
        refresh(); time.sleep(2); eq(st()['state'], 'on', 'один ответ 404 не отключает')
        for _ in range(2): refresh(); time.sleep(2)
        state('gone', 10); direct_ok(); eq(set_link(link_url()), {'ok': True}); state('on', 60); through(); eq(len(C.hwids), 2, 'место то же')

    @test
    def startup():
        """сразу после запуска, пока автовыбор ещё не измерил серверы: TCP и QUIC, и с мёртвым запасным сервером"""
        def run(what):
            r('ubus call aproxy-roof restart_xray'); t = time.time(); on = None; bad = []; n = 0
            while time.time() - t < 45:
                s = st()['state']; x = home('curl -4 -s -m 3 http://vpn.example/', False).stdout.strip(); q = home(f'{M.C}/tools/quic client 45.90.3.1:443 vpn.example', False); q = q.stdout.strip() or 'нет'; n += 1
                if s == 'on' and on is None: on = time.time() - t
                if x != VPN4 and s == 'on' or x == '': bad.append(f'{time.time() - t:.0f}с tcp={x or "нет"}')
                if q == 'нет': bad.append(f'{time.time() - t:.0f}с quic')
                time.sleep(1)
            measures.append((what, f'перехват через {on or -1:.0f} с, проб {n}, сбоев TCP {sum("tcp" in b for b in bad)}, QUIC {sum("quic" in b for b in bad)}; ' + ', '.join(bad[:4])))
            return bad
        b1 = run('после запуска, оба сервера живы'); M.vpn.p['45.90.1.10'].kill(); b2 = run('после запуска, запасной (fallbackTag) мёртв')
        M.vpn.stop(); M.vpn.start(); time.sleep(3)
        assert not [b for b in b1 + b2 if 'tcp' in b], (b1, b2)

    @test
    def nowan():
        """у провайдера нет интернета: Xray не перезапускаем, причина названа, потом всё само"""
        state('on', 60); checked(); p = pid(); wan(False); state('no_internet', 60); time.sleep(30); eq(st()['state'], 'no_internet'); eq(pid(), p, 'Xray перезапускался')
        wan(True); state('on', 60); through(); eq(pid(), p, 'Xray перезапускался')
        r('ifdown wan; ifdown wan6'); state('no_internet', 60); r('ifup wan; ifup wan6'); state('on', 90); wait('трафик', lambda: get('vpn.example') == VPN4, 30)

    @test
    def nowan_trial():
        """интернет пропал во время пробы нового конфига: конфиг не забракован и принят, когда связь вернулась"""
        good = M.panel.sub; state('on', 60); M.panel.sub = good.replace('Авто', 'Проба').replace('"20s"', '"21s"'); old = pid(); refresh()
        wait('новый Xray', lambda: pid() not in ('', old), 40, 0.2); wan(False); p = pid(); assert 'Проба' not in r('cat /etc/aproxy-roof/sub.json'), 'принят раньше времени'
        state('no_internet', 60); time.sleep(60); eq(pid(), p, 'Xray перезапускался'); eq(r('ls /var/run/aproxy-roof/sub.bad', False).stdout, '', 'забракован')
        wan(True); state('on', 60); wait('принят', lambda: 'Проба' in r('cat /etc/aproxy-roof/sub.json'), 60); through(); M.panel.sub = good; refresh(); wait('возврат', lambda: 'Авто' in r('cat /etc/aproxy-roof/sub.json'), 90)

    @test
    def freeze():
        """сервер замирает после 92 КБ: заметили, сравнили с прямым выходом, ушли напрямую, вернулись; такой новый конфиг не принят"""
        state('on', 60); checked(); M.vpn.freeze(); time.sleep(1); assert len(home('curl -s -m 5 http://vpn.example/')) , 'короткие запросы должны проходить'
        r('ubus call aproxy-roof restart_xray'); t = time.time(); state('on', 60); state('direct', 120); measures.append(('замирание после 92 КБ: от запуска до прямого интернета, с', round(time.time() - t))); direct_ok()
        assert 'stalls' in r('logread'); M.vpn.stop(); M.vpn.start(); r('ubus call aproxy-roof restart_xray'); state('on', 60); checked(); through()
        good = M.panel.sub; M.vpn.freeze(); M.vpn.f.pop().stop(); M.vpn.start('45.90.1.11')
        only = json.loads(good); only[0]['outbounds'] = [o for o in only[0]['outbounds'] if o['tag'] != 'proxy-1']; only[0]['routing']['balancers'][0]['fallbackTag'] = 'proxy-2'; alive = json.dumps(only)
        M.panel.sub = alive; refresh(); wait('рабочий конфиг', lambda: 'proxy-1' not in r('cat /etc/aproxy-roof/sub.json'), 90); state('on', 60)
        frozen = json.loads(good); frozen[0]['outbounds'] = [o for o in frozen[0]['outbounds'] if o['tag'] != 'proxy-2']; M.panel.sub = json.dumps(frozen); refresh()
        wait('отказ', lambda: 'new config: no connectivity' in r('logread | tail -n 40'), 150); assert 'proxy-2' in r('cat /etc/aproxy-roof/sub.json'); state('on', 60); through()
        M.vpn.stop(); M.vpn.start(); M.panel.sub = good; refresh(); wait('возврат', lambda: 'Авто' in r('cat /etc/aproxy-roof/sub.json') , 90); state('on', 60)

    @test
    def badconfig():
        """битый конфиг, негодный для Xray и без связи: остаётся прежний"""
        good = M.panel.sub; keep = r('sha256sum < /etc/aproxy-roof/sub.json')
        for bad in ('<html>', json.dumps([{**json.loads(good)[0], 'routing': {'rules': [{'domain': ['regexp:('], 'outboundTag': 'direct'}]}}]), subscription(M.vpn.pub, server='45.90.1.77')):
            M.panel.sub = bad; refresh(); time.sleep(10); state('on', 150); through(); eq(r('sha256sum < /etc/aproxy-roof/sub.json'), keep, 'прежний конфиг')
        M.panel.sub = subscription(M.vpn.pub, extra={'extra': 1}).replace('Авто', 'Новый'); refresh()
        wait('новый конфиг сохранён', lambda: 'Новый' in r('cat /etc/aproxy-roof/sub.json'), 120); state('on', 60); through()
        M.panel.sub = good; refresh(); wait('возврат', lambda: 'Авто' in r('cat /etc/aproxy-roof/sub.json'), 60); state('on', 60)

    @test
    def noipv6():
        """IPv6 на роутере выключен целиком: VPN работает"""
        r('sysctl -qw net.ipv6.conf.all.disable_ipv6=1; service aproxy-roof restart', False); time.sleep(3); state('on', 90); through(); p = pid(); time.sleep(15); eq(pid(), p, 'Xray перезапускался')
        r('sysctl -qw net.ipv6.conf.all.disable_ipv6=0; service network restart', False); time.sleep(8); r('service aproxy-roof restart'); time.sleep(3); state('on', 120); wait('IPv6', lambda: udp('2a0f:9000:3::1', 6) == '2a0f:9000:9::9', 60)

    @test
    def reinstall():
        """скрипт ещё раз: та же версия, новая, испорченная; репозитории OpenWrt молчат. Ссылка цела"""
        eq(setup()[0], 0); state('on', 90); through()
        out = f'{RUN}/www/new'; build(out, PKG_VERSION='0.3.0'); w = r('cat /etc/apk/world')
        os.rename(MIRROR, MIRROR + '.x'); x = setup('new'); os.rename(MIRROR + '.x', MIRROR); eq(x[0], 0, x[1]); eq(ver()[0], '0.3.0'); state('on', 90); through()
        with open(f'{out}/aproxy-roof-0.3.0.apk', 'ab') as f: f.write(b'x')
        assert setup('new')[0]; eq(ver()[0], '0.3.0'); eq(st()['state'], 'on'); eq(sorted(r('cat /etc/apk/world').split()), sorted(w.split()), 'список пакетов')

    @test
    def switch():
        """Включить и Выключить"""
        r("ubus call aproxy-roof set_enabled '{\"enabled\":false}'"); state('off', 10); direct_ok(); eq(r('uci get aproxy-roof.main.enabled').strip(), '0')
        r("ubus call aproxy-roof set_enabled '{\"enabled\":true}'"); state('on', 60); through()

    @test
    def servers():
        """серверы: отклик и скорость каждого, выбор вручную, мёртвый сервер, пропавший из подписки, снова автовыбор"""
        def call(m, **a): return json.loads(r(f'ubus call aproxy-roof {m} ' + shlex.quote(json.dumps(a, ensure_ascii=False)), timeout=30))
        def tested(sec=60): wait('конец проверки', lambda: not st()['testing'], sec); return call('servers')['results']
        def chosen(name, s='on'): eq(call('choose', name=name), {'ok': True}); time.sleep(1); wait('переключение', lambda: not st()['switching'], 40); state(s, 90)
        l = call('servers'); eq([(x['name'], x['auto']) for x in l['servers']], [('Авто', True), ('Germany 🇩🇪', False), ('Germany HY2 🇩🇪', False), ('Germany Packet-Up  🇩🇪', False), ('Sweden 🇸🇪', False), ('Finland HY2 🇫🇮', False)])
        assert not any(x in json.dumps(l) for x in ('45.90.', 'n1.example', '6ba7b810')), 'адрес или ключ сервера виден'
        m = free_mem(); t = time.time(); p = pid(); eq(call('test', kind='ping', names=[])['ok'], True); eq(call('test', kind='ping', names=[])['error'], 'busy'); time.sleep(2); low = free_mem(); res = tested()
        measures.append(('отклик всех серверов, с', round(time.time() - t))); measures.append(('проверка серверов: памяти нужно, МБ', m - low))
        assert all(res[n]['delay'] > 0 for n in ('Germany 🇩🇪', 'Germany HY2 🇩🇪', 'Sweden 🇸🇪')), res; eq(res['Finland HY2 🇫🇮']['delay'], 0); eq(pid(), p, 'рабочий Xray тронут'); eq(r('pidof xray | wc -w').strip(), '1', 'проверочный Xray остался')
        assert 'test-xray' not in r('ls /var/run/aproxy-roof')
        call('test', kind='speed', names=['Sweden 🇸🇪']); res = tested(); assert res['Sweden 🇸🇪']['speed'] > 5e7 / SLOW ** 2, res
        call('test', kind='speed', names=['@direct', '@vpn']); res = tested(); assert res['@direct']['speed'] > 1e7 / SLOW ** 2 and res['@vpn']['speed'] > 5e7 / SLOW ** 2, res
        eq(call('test', kind='speed', names=['нет такого'])['error'], 'server'); eq(call('choose', name='нет такого')['error'], 'server')
        chosen('Sweden 🇸🇪'); eq(st()['server'], 'Sweden 🇸🇪'); eq(get('vpn.example'), VPN4); eq(get('direct.example'), WAN4); x = r('cat /var/run/aproxy-roof/xray.json'); assert '45.90.1.11' in x and '"proxy-1"' not in x
        r('service aproxy-roof restart'); time.sleep(3); state('on', 60); eq(st()['server'], 'Sweden 🇸🇪', 'выбор после перезапуска')
        settings(keep=True); chosen('Finland HY2 🇫🇮', 'direct'); direct_ok(); settings(keep=False); chosen(''); through(); eq(st()['server'], None)
        good = M.panel.sub; M.panel.sub = good.replace('Sweden 🇸🇪', 'Sweden 🇸🇪 | 0/10 Гб'); refresh(); wait('счётчик', lambda: '0/10' in r('cat /etc/aproxy-roof/sub.json'), 90); state('on', 60); chosen('Sweden 🇸🇪 | 0/10 Гб')
        M.panel.sub = good.replace('Sweden 🇸🇪', 'Sweden 🇸🇪 | 2/10 Гб'); refresh(); wait('счётчик изменился', lambda: st()['server'] == 'Sweden 🇸🇪 | 2/10 Гб', 90); state('on', 60); M.panel.sub = good; refresh(); wait('прежняя подписка', lambda: '/10' not in r('cat /etc/aproxy-roof/sub.json'), 90); state('on', 60)
        chosen('Sweden 🇸🇪'); good = M.panel.sub; M.panel.sub = json.dumps([c for c in json.loads(good) if 'Sweden' not in c['remarks']], ensure_ascii=False); refresh()
        wait('автовыбор', lambda: st()['server'] is None, 60); state('on', 60); through(); M.panel.sub = good; refresh(); wait('возврат', lambda: 'Sweden' in r('cat /etc/aproxy-roof/sub.json'), 90); state('on', 60)

    @test
    def updates():
        """кнопка «Обновить Xray»: нечего ставить, чужая подпись, битый файл, хороший, без интернета, плохой, мало места, при выключенном VPN"""
        w = r('cat /etc/apk/world'); cur = lambda: ver()[1]; state('on', 60); checked()
        eq(job_done()['result'], 'none'); eq(cur(), VER['XRAY'])
        # чужой ключ
        f = xray('26.11.10'); sh(f'openssl ecparam -name prime256v1 -genkey -noout -out {RUN}/evil.key; cd {MIRROR} && {C}/tools/apk mkndx --allow-untrusted --sign-key {RUN}/evil.key -o packages.adb *.apk')
        u = job_done(); eq(u['result'], 'failed', 'чужая подпись'); eq(cur(), VER['XRAY'])
        # файл изменён после подписи
        index()
        with open(f, 'r+b') as h: h.seek(5000); h.write(b'zzzz')
        u = job_done(); eq(u['result'], 'failed', 'подменённый файл'); eq(cur(), VER['XRAY']); eq(st()['state'], 'on'); os.unlink(f)
        xray('26.11.11', need='stand-dep'); u = job_done(); eq(u['result'], 'installed', 'хороший Xray, которому нужен ещё один пакет: ' + str(u)); eq(cur(), '26.11.11'); r('ls /usr/share/stand-dep/ok'); state('on', 60); through()
        eq(job_done()['result'], 'none')
        # нет интернета сразу после установки
        checked(); xray('26.11.12'); r('ubus call aproxy-roof update')
        wait('установлен', lambda: '26.11.12' in r('apk list -I xray-core'), 60, 0.3); wan(False); time.sleep(170); assert '26.11.12' in r('apk list -I xray-core'), 'откат без интернета'; eq(st()['state'], 'no_internet'); wan(True)
        eq(wait('итог', lambda: (lambda u: u if u['version'] == '26.11.12' else None)(st()['update']), 120)['result'], 'installed'); state('on', 60); through(); checked()
        # мало места для второй копии Xray
        r(f'dd if=/dev/urandom of=/etc/filler bs=1M count={free_disk() - 20} 2>/dev/null; sync')
        bad = xray('26.11.13', broken=True); d = free_disk(); t = time.time(); u = job_done(); eq(u['result'], 'rolled_back', 'плохой Xray: ' + str(u)); measures.append(('плохой Xray: весь путь с возвратом, с', round(time.time() - t)))
        eq(cur(), '26.11.12', 'вернулся прежний'); state('on', 60); through(); checked(); assert abs(free_disk() - d) <= 3, 'после возврата остался мусор'; assert not r('ls /usr/lib/aproxy-roof/prev; find /usr /etc /lib -xdev -name "*.aproxy-roof-new"', False).stdout
        # повторная попытка той же версии
        u = job_done(); eq(u['result'], 'rolled_back', 'повтор: ' + str(u)); eq(cur(), '26.11.12'); state('on', 60); through(); os.unlink(bad)
        r(f'dd if=/dev/urandom of=/etc/filler2 bs=1M count={free_disk() - 4} 2>/dev/null; sync'); xray('26.11.14'); u = job_done(); r('rm /etc/filler /etc/filler2; sync'); eq((u['result'], u['reason']), ('failed', 'no_space')); eq(cur(), '26.11.12')
        r("ubus call aproxy-roof set_enabled '{\"enabled\":false}'"); state('off', 10); u = job_done(); eq(u['result'], 'installed', str(u)); eq(cur(), '26.11.14'); direct_ok(); r("ubus call aproxy-roof set_enabled '{\"enabled\":true}'"); state('on', 60); through()
        eq(r('cat /etc/apk/world'), w, 'список пакетов'); r('apk audit --system 2>/dev/null; apk add --no-network --simulate 2>&1')

    @test
    def powercut():
        """питание пропало посреди обновления: прежний Xray на месте"""
        v = ver()[1]
        r('P=/usr/lib/aproxy-roof/prev; mkdir -p $P/usr/bin $P/lib/apk/db; ln /usr/bin/xray $P/usr/bin/xray; cp /lib/apk/db/installed $P/lib/apk/db/;'
          'echo \'{"version":"26.11.15"}\' > $P/.job; echo broken > /usr/bin/x.new; mv /usr/bin/x.new /usr/bin/xray; sed "s/26\\.11\\.14/26.11.15/" /lib/apk/db/installed > /tmp/i; cp /tmp/i /lib/apk/db/i.new; mv /lib/apk/db/i.new /lib/apk/db/installed')
        r('sync; reboot', False); time.sleep(8); M.panel.router_vm.ready(); state('on', 120); through(); eq(ver()[1], v)
        eq(st()['update']['result'], 'rolled_back'); assert 'prev' not in r('ls /usr/lib/aproxy-roof', False).stdout

    @test
    def security():
        """чужой сертификат: ссылка не принята, VPN работает"""
        eq(set_link('https://badcert.example/s/x')['error'], 'offline', 'чужой сертификат'); eq(st()['state'], 'on')

    @test
    def unlink():
        """отвязка на странице и подключение снова тем же устройством"""
        n = len(M.panel.hwids); r('ubus call aproxy-roof unlink'); state('unlinked', 10); direct_ok(); eq([f for f in r('ls /etc/aproxy-roof').split() if f != 'lists.json'], ['hwid', 'state.json'])   # свои списки остаются
        assert M.panel.token not in r('cat /etc/aproxy-roof/*.json'); eq(set_link(link_url()), {'ok': True}); state('on', 60); through(); eq(len(M.panel.hwids), n, 'место то же')

    @test
    def page():
        """LuCI: страница разрешена только после входа и умеет только нужное"""
        r("echo -e 'stand\\nstand' | passwd root")
        def rpc(sid, o, m, a={}):
            return json.loads(home("curl -s http://192.168.1.1/ubus -d '" + json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': 'call', 'params': [sid, o, m, a]}) + "'"))
        no = '0' * 32; assert 'error' in rpc(no, 'aproxy-roof', 'status')
        sid = rpc(no, 'session', 'login', {'username': 'root', 'password': 'stand'})['result'][1]['ubus_rpc_session']
        eq(rpc(sid, 'aproxy-roof', 'status')['result'][1]['state'], 'on'); assert 'error' in rpc(sid, 'aproxy-roof', 'restart_xray')
        eq(rpc(sid, 'aproxy-roof', 'set_link', {'url': 'x'})['result'][1]['error'], 'link'); eq(rpc(sid, 'aproxy-roof', 'set_enabled', {'enabled': True})['result'][0], 0); assert 'aproxy-roof' in home('curl -s http://192.168.1.1/luci-static/resources/view/aproxy-roof/main.js')

    @test
    def remove():
        """удаление: сеть и файлы как до установки"""
        hw = r('cat /etc/aproxy-roof/hwid')
        x = r('apk del aproxy-roof 2>&1', timeout=90); direct_ok()
        if r('uci -q get network.exit', False).stdout:   # WireGuard поставил тест via
            r('ifdown exit; uci delete network.exit; uci delete network.peer; uci commit network; service network reload; apk del luci-proto-wireguard kmod-wireguard wireguard-tools 2>&1'); wait('интерфейс убран', lambda: 'exit' not in r('ls /sys/class/net'), 20); time.sleep(3); direct_ok()
        r('sed -i "s/^root:.*/root:::0:99999:7:::/" /etc/shadow'); eq(net_state(), M.before, 'сеть и настройки')
        left = r("find / -xdev -name '*aproxy-roof*' 2>/dev/null | grep -vE '^/(proc|sys|rom)' ; grep -i aproxy-roof /etc/apk/world; ls /usr/bin/xray /etc/init.d/xray; ls -d /etc/aproxy-roof /usr/share/aproxy-roof* 2>/dev/null", False).stdout.strip()
        eq(left, '', 'остались файлы'); r('sync; reboot', False); time.sleep(8); M.panel.router_vm.ready(); wait('интернет', lambda: get('direct.example') == WAN4, 30)
        measures.append(('после удаления: свободно места, МБ', free_disk()))
        # Поставили заново: для панели это то же устройство
        code, text = setup(); assert code == 0, text; wait('служба', lambda: r('cat /etc/aproxy-roof/hwid') == hw, 30); r('apk del aproxy-roof 2>&1', timeout=90)
