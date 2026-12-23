"""Проверки стенда. Порядок важен: установка, подключение, работа, отказы, обновления, удаление."""
import json, os, re, shlex, shutil, time


def load(m):
    g = globals()
    for k in ('r', 'home', 'st', 'state', 'get', 'udp', 'quic', 'wan', 'eq', 'wait', 'direct_ok', 'net_state', 'free_mem', 'free_disk', 'rss', 'measures',
              'test', 'subscription', 'xray', 'index', 'MIRROR', 'KEY', 'build', 'sh', 'VPN4', 'WAN4', 'HOME6', 'RUN', 'ARCH', 'SLOW', 'VER', 'ROOT', 'C'): g[k] = getattr(m, k)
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
        h = C.sub_headers; assert re.fullmatch(r'owrt-[0-9a-f]{32}', h['x-hwid']), h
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
        assert 'замирает' in r('logread'); M.vpn.stop(); M.vpn.start(); r('ubus call aproxy-roof restart_xray'); state('on', 60); checked(); through()
        good = M.panel.sub; M.vpn.freeze(); M.vpn.f.pop().stop(); M.vpn.start('45.90.1.11')
        only = json.loads(good); only[0]['outbounds'] = [o for o in only[0]['outbounds'] if o['tag'] != 'proxy-1']; only[0]['routing']['balancers'][0]['fallbackTag'] = 'proxy-2'; alive = json.dumps(only)
        M.panel.sub = alive; refresh(); wait('рабочий конфиг', lambda: 'proxy-1' not in r('cat /etc/aproxy-roof/sub.json'), 90); state('on', 60)
        frozen = json.loads(good); frozen[0]['outbounds'] = [o for o in frozen[0]['outbounds'] if o['tag'] != 'proxy-2']; M.panel.sub = json.dumps(frozen); refresh()
        wait('отказ', lambda: 'новый конфиг не дал связи' in r('logread | tail -n 40'), 150); assert 'proxy-2' in r('cat /etc/aproxy-roof/sub.json'); state('on', 60); through()
        M.vpn.stop(); M.vpn.start(); M.panel.sub = good; refresh(); wait('возврат', lambda: 'Авто' in r('cat /etc/aproxy-roof/sub.json') , 90); state('on', 60)

    @test
    def badconfig():
        """битый конфиг, негодный для Xray и без связи: остаётся прежний"""
        good = M.panel.sub; keep = r('sha256sum < /etc/aproxy-roof/sub.json')
        for bad in ('<html>', json.dumps([{**json.loads(good)[0], 'routing': {'rules': [{'domain': ['geosite:net-takogo'], 'outboundTag': 'direct'}]}}]), subscription(M.vpn.pub, server='45.90.1.77')):
            M.panel.sub = bad; refresh(); time.sleep(4); state('on', 120); through(); eq(r('sha256sum < /etc/aproxy-roof/sub.json'), keep, 'прежний конфиг')
        M.panel.sub = subscription(M.vpn.pub, extra={'extra': 1}).replace('Авто', 'Новый'); refresh()
        wait('новый конфиг сохранён', lambda: 'Новый' in r('cat /etc/aproxy-roof/sub.json'), 60); state('on', 60); through()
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
        out = f'{RUN}/www/new'; build(out, PKG_VERSION='0.2.0'); w = r('cat /etc/apk/world')
        os.rename(MIRROR, MIRROR + '.x'); x = setup('new'); os.rename(MIRROR + '.x', MIRROR); eq(x[0], 0, x[1]); eq(ver()[0], '0.2.0'); state('on', 90); through()
        with open(f'{out}/aproxy-roof-0.2.0.apk', 'ab') as f: f.write(b'x')
        assert setup('new')[0]; eq(ver()[0], '0.2.0'); eq(st()['state'], 'on'); eq(r('cat /etc/apk/world'), w, 'список пакетов')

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
        chosen('Finland HY2 🇫🇮', 'direct'); direct_ok(); chosen(''); through(); eq(st()['server'], None)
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
        n = len(M.panel.hwids); r('ubus call aproxy-roof unlink'); state('unlinked', 10); direct_ok(); eq(r('ls /etc/aproxy-roof').split(), ['hwid', 'state.json'])
        assert M.panel.token not in r('cat /etc/aproxy-roof/state.json'); eq(set_link(link_url()), {'ok': True}); state('on', 60); through(); eq(len(M.panel.hwids), n, 'место то же')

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
        x = r('apk del aproxy-roof 2>&1', timeout=90); direct_ok()
        r('sed -i "s/^root:.*/root:::0:99999:7:::/" /etc/shadow'); eq(net_state(), M.before, 'сеть и настройки')
        left = r("find / -xdev -name '*aproxy-roof*' 2>/dev/null | grep -vE '^/(proc|sys|rom)' ; grep -i aproxy-roof /etc/apk/world; ls /usr/bin/xray /etc/init.d/xray; ls -d /etc/aproxy-roof /usr/share/aproxy-roof* 2>/dev/null", False).stdout.strip()
        eq(left, '', 'остались файлы'); r('sync; reboot', False); time.sleep(8); M.panel.router_vm.ready(); wait('интернет', lambda: get('direct.example') == WAN4, 30)
        measures.append(('после удаления: свободно места, МБ', free_disk()))
