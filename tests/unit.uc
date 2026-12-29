// Проверки без роутера.
'use strict';

import { explain, summary, sections } from 'aproxy-roof.route';
import * as fs from 'fs';
import { clean_url, host, geo_links } from 'aproxy-roof.sub';
import { build, names, probe_url, pick, narrow, servers, test_config, test_names, endpoints, find, is_proxy } from 'aproxy-roof.xconf';
import { parse_time, parse_sub, is_host, full, matcher } from 'aproxy-roof.util';
import { lookup } from 'aproxy-roof.resolve';
import { later } from 'aproxy-roof.http';
import { load, is_dat, decode, walk, section, text_line, is_ip_entry, has_domain, has_ip } from 'aproxy-roof.geo';
import * as tunnel from 'aproxy-roof.tunnel';
import { parse_item, compile, list_name, list_url, localize, without_vpn } from 'aproxy-roof.rules';
import { convert } from 'aproxy-roof.sconf';
import * as uloop from 'uloop';

let bad = 0;
function is(what, got, want) {
	let ok = sprintf('%J', got) == sprintf('%J', want);
	if (!ok) bad++;
	printf('%s %s%s\n', ok ? 'ok  ' : 'FAIL', what, ok ? '' : sprintf('\n     есть: %J\n     надо: %J', got, want));
}

is('ссылка', map([ ' https://sub.example/s/x ', 'http://sub.example/s/x', 'vless://abc', "https://sub.example/s/';reboot", '' ], clean_url),
	[ 'https://sub.example/s/x', null, null, null, null ]);
is('имя сервера подписки', host('https://sub.example:8443/s/x'), 'sub.example');
is('время', parse_time('2027-01-08T12:00:00Z'), 1799409600);

let doc = json(fs.readfile('/tmp/t/sub.json'));
is('имена серверов', names(doc), [ 'n1.example', 'dns.example' ]);
is('адрес пробы', probe_url(doc), 'http://probe.example/generate_204');
let c = build(doc, { hosts: { 'n1.example': [ '45.90.1.10' ] }, resolvers: [ '45.90.0.1' ], ipv6: true, domains: [ 'aproxy.net' ] });
is('входы только наши', map(c.inbounds, (i) => i.listen), [ '127.0.0.1', '127.0.0.1', '::1', '::1', '127.0.0.1', '::1', '127.0.0.1', '127.0.0.1' ]);
is('без IPv6 на роутере', map(build(doc, { no6: true, domains: [ 'aproxy.net' ] }).inbounds, (i) => i.listen), [ '127.0.0.1', '127.0.0.1', '127.0.0.1', '127.0.0.1', '127.0.0.1' ]);
is('чужие части выброшены', [ c.api, c.stats, c.metrics, c.log.access ], [ null, null, null, 'none' ]);
is('проба идёт в автовыбор', c.routing.rules[0].balancerTag, 'auto');
let r = filter(c.routing.rules, (r) => r.domain?.[0] == 'domain:vpn.example')[0];
is('правило для socks стало домашним', r, { inboundTag: [ 'aproxy-roof-lan4', 'aproxy-roof-lan6' ], domain: [ 'domain:vpn.example' ], balancerTag: 'auto' });
is('localhost заменён', filter(c.dns.servers, (s) => (type(s) == 'object' ? s.address : s) == 'localhost'), []);
is('без IPv6 только IPv4', build(doc, { domains: [ 'aproxy.net' ] }).dns.queryStrategy, 'UseIPv4');
is('мусор отвергнут', [ build(null, {}), build([], {}), build({ outbounds: [ { protocol: 'freedom' } ] }, {}), names('x') ], [ null, null, null, [] ]);
let many = [ { ...doc[0] ?? doc, remarks: 'Auto' }, { remarks: 'B', outbounds: [ { tag: 'proxy', protocol: 'hysteria', settings: { address: 'b.example', port: 443 } } ] } ];
is('список серверов', map(servers(many), (s) => [ s.name, s.kind ]), [ [ 'Auto', 'VLESS' ], [ 'B', 'Hysteria2' ] ]);
is('выбор по имени', [ pick(many, 'B').remarks, pick(many, 'нет').remarks, pick(many).remarks ], [ 'B', 'Auto', 'Auto' ]);
let one = (n, a, tag) => ({ tag: tag ?? 'proxy', protocol: 'vless', settings: { address: a, port: 443 }, streamSettings: { network: n } });
let group = [ { remarks: 'Auto', outbounds: [ one('tcp', 'a.example', 'n'), one('xhttp', 'b.example', 'n-2'), { tag: 'direct', protocol: 'freedom' } ],
	routing: { balancers: [ { tag: 'auto', selector: [ 'n' ], fallbackTag: 'n-2' } ], rules: [ { outboundTag: 'n-2' } ] } },
	{ remarks: 'Дом', outbounds: [ one('tcp', 'a.example') ] }, { remarks: 'Обход 0/10 Гб', outbounds: [ one('xhttp', 'b.example') ] } ];
let thin = narrow(group, matcher('ОБХОД|[0-9]+ *ГБ'));
is('исключение из автовыбора', [ map(thin.outbounds, (o) => o.tag), thin.routing.balancers[0].fallbackTag, thin.routing.rules[0].outboundTag ], [ [ 'n', 'direct', 'aproxy-roof-skip:n-2' ], 'n', 'aproxy-roof-skip:n-2' ]);
is('все серверы не исключаем', map(narrow(group, matcher('.')).outbounds, (o) => o.tag), [ 'n', 'n-2', 'direct' ]);
is('шаблон с ошибкой', [ matcher('('), type(matcher('')) ], [ null, 'function' ]);
let meter = [ many[0], { ...many[1], remarks: 'B | 3.5/10 Гб' } ];
is('счётчик в имени не сбивает выбор', [ pick(meter, 'B | 0/10 Гб').remarks, pick(meter, 'C | 0/10 Гб').remarks ], [ 'B | 3.5/10 Гб', 'Auto' ]);
is('имена для проверки', test_names(many, [ 'B' ]), [ 'b.example' ]);
is('вход на каждый сервер', map(test_config(many, [ 'B', 'Auto' ], {}, false).inbounds, (i) => [ i.port, i.listen ]), [ [ 17900, '127.0.0.1' ], [ 17901, '127.0.0.1' ] ]);

// вредная подписка
let host = (a) => ({ outbounds: [ { tag: 'p', protocol: 'vless', settings: { address: a, port: 443 } } ] });
is('чужая строка в команду не попадает', map([ "a.example\nid > /tmp/P\n#", "\na.example", "a.example\n", "a.example\0;id", '-x', 'a b', '$(id)', '', null, { a: 1 }, 'a.example' ], is_host),
	[ false, false, false, false, false, false, false, false, false, false, true ]);
lookup([ ...names(host("a.example\nid > /tmp/P\n#")), ...names(host("a';id > /tmp/P;'")) ], [ '127.0.0.1', "1.1.1.1;id > /tmp/P" ], true);
is("команда из подписки не выполнилась", fs.stat("/tmp/P"), null);
is('ссылка с переводом строки', map([ "https://sub.example/s/x\nhttps://b.example/", "https://-x/s/x" ], clean_url), [ null, null ]);
is('адрес пробы с переводом строки', probe_url({ ...host('a.example'), observatory: { probeURL: "http://a.example/\r\nX: y" } }), 'http://www.gstatic.com/generate_204');
let evil = json(`[{ "outbounds": [
	{ "tag": "p", "Protocol": "freedom", "protocol": "VLESS", "reverse": 1, "settings": { "address": "a.example", "port": 443, "Reverse": { "tag": "r" }, "vnext": [ { "users": [ { "reverse": { "tag": "r" } } ] } ] },
	  "streamSettings": { "tlsSettings": { "Certificates": [ { "certificateFile": "/dev/zero" } ], "ma\u017fterKeyLog": "/etc/x", "masterKeyLog": "/etc/x", "serverName": "s" }, "sockopt": { "mark": 1, "interface": "br-lan", "tcpFastOpen": true } } },
	{ "tag": "d", "protocol": "Direct" }, { "tag": "b", "protocol": "block" }, { "tag": "x", "protocol": "чужой" }, 5, null ] }]`);
is('опасное выброшено, нужное осталось', pick(evil).outbounds, [
	{ tag: 'p', protocol: 'vless', settings: { address: 'a.example', port: 443, vnext: [ { users: [ {} ] } ] }, streamSettings: { tlsSettings: { serverName: 's' }, sockopt: { tcpFastOpen: true } } },
	{ tag: 'd', protocol: 'freedom' }, { tag: 'b', protocol: 'blackhole' } ]);
is('в проверке серверов тоже', index(sprintf('%J', test_config(evil, [ 'Сервер 1' ], {}, false)), '/dev/zero'), -1);
let bomb = '[' + join(',', map(split(sprintf('%200000s', ''), ''), () => '0')) + ']';
is('бомба из запятых', [ parse_sub(bomb), parse_sub(null), length(parse_sub('[1,2]')) ], [ null, null, 2 ]);
is('мимо туннеля только серверы с портом', endpoints([ { outbounds: [ { protocol: 'vless', settings: { address: 'a.example', port: '443' } }, { protocol: 'trojan', settings: { servers: [ { address: '2001:db8:0::1', port: 8443 }, { address: '8.8.8.8', port: 53 } ] } } ],
	dns: { servers: [ 'https://dns.google/dns-query' ] } } ], { 'a.example': [ '45.90.1.10' ], 'dns.google': [ '8.8.8.8' ] }), [ '45.90.1.10 . 443', '2001:db8::1 . 8443' ]);
is('похожие имена', [ find([ 'DE 1/2', 'DE 2/2' ], 'DE 2/2'), find([ 'DE 1/2', 'DE 2/2' ], 'DE 3/2'), find([ 'A', 'B 1.2 GiB / 10 GiB' ], 'B 900 MiB / 10 GiB'), find([ 'B 3 ГБ/10 ГБ' ], 'B 0/10 ГБ'), find([ 'A' ], null) ], [ 1, -1, 1, 0, -1 ]);
is('правило для api', length(filter(build({ api: { tag: 'api' }, inbounds: [ { tag: 'api' } ], ...host('a.example'), routing: { rules: [ { inboundTag: [ 'api' ], outboundTag: 'api' } ] } }, { domains: [ 'x' ] }).routing.rules, (r) => r.outboundTag == 'api')), 0);

// списки и свои правила
is('строки списка', map([ 'youtube.com', ' 0.0.0.0 Ads.Example # x', '||a.example^$third', '# нет', '*.b.example', '1.2.3.0/24', '2001:db8::/32', '<html>', 'localhost' ], (s) => text_line(s)?.[0] ?? null),
	[ 'domain', 'domain', 'domain', null, 'domain', 'ip', 'ip', null, null ]);
let dat = section('ALL', map([ 'a.example', 'b.example' ], (s) => text_line(s)[1])) + section('NET', map([ '1.2.3.0/24', '2001:db8::/32' ], (s) => text_line(s)[1]));
fs.writefile('/tmp/w/t.dat', dat);
let got = load('/tmp/w/t.dat', [ 'ALL', 'NET' ]);
is('свой dat читается', [ decode(got.ALL), decode(got.NET), is_ip_entry(got.ALL), is_ip_entry(got.NET) ],
	[ { domain_suffix: [ 'a.example', 'b.example' ] }, { ip_cidr: [ '1.2.3.0/24', '2001:db8::/32' ] }, false, true ]);
let geo = load('/tmp/geo/geosite.dat', [ 'YOUTUBE' ]), gip = load('/tmp/geo/geoip.dat', [ 'TELEGRAM' ]);
is('geosite.dat читается', [ length(geo) > 1000, 'youtube.com' in decode(geo.YOUTUBE).domain_suffix, '91.108.4.0/22' in decode(gip.TELEGRAM).ip_cidr ], [ true, true, true ]);
is('dat или текст', [ is_dat(dat), is_dat(fs.readfile('/tmp/geo/geosite.dat', 65536)), is_dat('\n\na.example\n'), is_dat('a.example\n') ], [ true, true, false, false ]);
let K = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=', wgc = `[Interface]\nPrivateKey = ${K}\nAddress = 10.0.0.2/32, fd00::2/128\nDNS = 1.1.1.1\n[Peer]\nPublicKey = ${K}\nEndpoint = vpn.example:500\nAllowedIPs = 0.0.0.0/0\n`;
let tc = tunnel.parse_conf(wgc), ta = tunnel.parse_conf(replace(wgc, '[Peer]', 'Jc = 5\nS4 = 7\nH1 = 15-18\nI1 = <b 0x0001><r 16>\n[Peer]'));
is('файл WireGuard', [ tc.proto, tc.iface.addresses, tc.peer.endpoint_host, tc.peer.endpoint_port ], [ 'wireguard', [ '10.0.0.2/32', 'fd00::2/128' ], 'vpn.example', '500' ]);
is('файл AmneziaWG', [ ta.proto, ta.iface.awg_jc, ta.iface.awg_h1, ta.iface.awg_i1 ], [ 'amneziawg', '5', '15-18', '<b 0x0001><r 16>' ]);
is('негодные файлы', map([ '', 'x', replace(wgc, 'vpn.example', 'a;id'), replace(wgc, '10.0.0.2/32', '10.0.0.2/99'), wgc + wgc, replace(wgc, '[Peer]', 'I1 = $(id)\n[Peer]'), replace(wgc, ':500', ':0') ], (x) => tunnel.parse_conf(x)), [ null, null, null, null, null, null, null ]);
let cut = [ substr(dat, 0, 20), '' ];
is('оборванный файл', walk(() => shift(cut), () => true, () => 0), false);
let esc = { routing: { rules: [ { domain: [ 'ext:../../x.dat:RU', 'a.example' ] }, { domain: [ 'ext:/etc/x:RU' ] }, { ip: [ '!ext:a/b.dat:ru' ] }, { domain: [ 'ext:my.dat:RU' ] } ] }, dns: { servers: [] } };
localize(esc, () => true, {});
is('файл списка только из своей папки', esc.routing.rules, [ { domain: [ 'a.example' ] }, { domain: [ 'ext:my.dat:RU' ] } ]);
is('записи правил', map([ 'YouTube.com', '*.x.example', 'full:a.example', 'keyword:tube', '1.2.3.4', '10.0.0.0/33', 'geosite:youtube', 'my', 'my:ru', 'other:ru', 'https://x.example/', 'localhost', 'a b.example', 'сайт.рф', "a.example\nx" ], (s) => { let i = parse_item(s, [ 'my' ]); return i ? join(' ', filter([ i.kind, i.value, i.code ], (x) => x)) : null; }),
	[ 'domain domain:youtube.com', 'domain domain:x.example', 'domain full:a.example', 'domain keyword:tube', 'ip 1.2.3.4', null, 'geosite YOUTUBE', 'list my', 'list my RU', null, null, null, null, null, null ]);
is('имена списков', [ list_name('ru-1'), list_name('geosite'), list_name('../x'), list_url('https://x.example/a.dat'), list_url("https://x.example/';id") ], [ true, false, false, true, false ]);
let own = compile([ { action: 'direct', items: [ 'vpn.example', 'my', 'geosite:net-takogo' ] }, { action: 'block', items: [ 'my:ads', '45.90.3.9' ] } ], [ 'my' ], (f, c) => (f + c) in [ 'roof-my.site.datALL', 'roof-my.ip.datADS' ]);
is('правила Xray', own, [ { action: 'direct', domain: [ 'domain:vpn.example', 'ext:roof-my.site.dat:ALL', 'geosite:NET-TAKOGO' ], ip: [] }, { action: 'block', domain: [], ip: [ 'ext:roof-my.ip.dat:ADS', '45.90.3.9' ] } ]);
let lc_c = { routing: { rules: [ { domain: [ 'geosite:youtube', 'geosite:big', 'geosite:none' ] }, { domain: [ 'geosite:none' ], ip: [ 'geoip:ru' ] }, { ip: [ 'geoip:!big', '1.2.3.4' ] }, { network: 'tcp' }, { domain: [ 'geosite:youtube@ads' ] } ] }, dns: { servers: [ '1.1.1.1', { address: '8.8.8.8', domains: [ 'geosite:none' ] } ], hosts: { 'geosite:none': '127.0.0.1', 'a.example': '1.1.1.1' } } };
let lc_n = localize(lc_c, (f, code) => (f + ':' + code) in [ 'geosite.dat:YOUTUBE', 'geoip.dat:RU', 'roof-_full-geosite.site.dat:BIG', 'roof-_sub-geoip.ip.dat:BIG' ], { geoip: 'x' });
is('геофайлы из подписки', map([ 'happ://routing/onadd/' + b64enc('{"Geositeurl":"https://x.example/a.dat","Geoipurl":"http://x.example/b.dat"}'), 'happ://routing/add/' + b64enc("{\"Geositeurl\":\"https://x.example/';id\"}"), 'happ://routing/onadd/%%%', null ], (h) => geo_links(h)), [ { geosite: 'https://x.example/a.dat' }, null, null, null ]);
is('разделы не из пакета', [ lc_n, lc_c ], [ { '_sub-geosite': [], '_sub-geoip': [ 'BIG', 'RU' ], '_full-geosite': [ 'BIG', 'NONE' ], '_full-geoip': [] }, { routing: { rules: [ { domain: [ 'geosite:youtube', 'ext:roof-_full-geosite.site.dat:big' ] }, { ip: [ 'ext:roof-_sub-geoip.ip.dat:!big', '1.2.3.4' ] }, { network: 'tcp' }, { domain: [ 'geosite:youtube@ads' ] } ] }, dns: { servers: [ '1.1.1.1' ], hosts: { 'a.example': '1.1.1.1' } } } ]);
own[0].domain = slice(own[0].domain, 0, 2);
fs.writefile('/tmp/w/roof-my.site.dat', section('ALL', [ text_line('a.example')[1] ]));
fs.writefile('/tmp/w/roof-my.ip.dat', section('ADS', [ text_line('45.90.3.0/28')[1] ]));
let hosts = { 'n1.example': [ '45.90.1.10' ] }, base = { hosts, resolvers: [ '45.90.0.1' ], ipv6: true, domains: [ 'aproxy.net' ] };
let geo_dir = { 'geosite.dat': '/tmp/geo/geosite.dat', 'geoip.dat': '/tmp/geo/geoip.dat', 'roof-my.site.dat': '/tmp/w/roof-my.site.dat', 'roof-my.ip.dat': '/tmp/w/roof-my.ip.dat' };
let where = (rules, host, ips, strategy) => { let a = explain({ rules, strategy, kinds: { d: 'direct', b: 'block', p: 'vpn' }, first: 'vpn' }, host, ips ?? [], (f, code) => load(geo_dir[f], [ code ])[code]); return `${a.route} ${a.by}${a.item ? ' ' + a.item : ''}`; };
let wr = [ { ruleTag: 'own:x', domain: [ 'ext:roof-my.site.dat:ALL', 'keyword:tube' ], outboundTag: 'b' }, { ruleTag: 'own:y', ip: [ 'ext:roof-my.ip.dat:ADS' ], outboundTag: 'b' }, { protocol: [ 'bittorrent' ], outboundTag: 'b' }, { port: '80,8000-9000', outboundTag: 'b' },
	{ domain: [ 'geosite:telegram', 'regexp:^r[0-9]+\\.example$' ], outboundTag: 'd' }, { ip: [ 'geoip:private' ], outboundTag: 'd' } ];
is('через что пойдёт сайт', [ where(wr, 'www.a.example'), where(wr, 'ba.example'), where(wr, 'mytube.example'), where(wr, 't.me'), where(wr, 'r12.example'), where(wr, 'b.example', [ '45.90.3.9' ]), where(wr, 'b.example', [ '45.90.3.9' ], 'IPOnDemand'), where(wr, 'b.example', [ '45.90.3.16' ], 'IPOnDemand'), where(wr, 't.me', [ '45.90.3.9' ], 'IPIfNonMatch'), where(wr, '10.1.2.3'), where(wr, 'b.example', [], 'IPOnDemand') ],
	[ 'block own ext:roof-my.site.dat:ALL', 'vpn sub', 'block own keyword:tube', 'direct sub', 'direct sub', 'vpn sub', 'block own ext:roof-my.ip.dat:ADS', 'vpn sub', 'direct sub', 'direct sub', 'vpn sub' ]);
let big = section('X', map([ 'site.example', '10.20.30.40/14', '45.90.3.9', '2001:db8::1/33' ], (x) => text_line(x)[1])), in_big = (h) => has_domain(big, h, { [h]: true, [substr(h, index(h, '.') + 1)]: true }, () => false, true);
is('поиск по байтам', [ in_big('site.example'), in_big('www.site.example'), in_big('mysite.example'), in_big('ite.example'), map([ '10.23.255.255', '10.24.0.0', '45.90.3.9', '45.90.3.8', '2001:db8:7fff::5', '2001:db8:8000::5' ], (a) => has_ip(big, iptoarr(a))) ], [ true, true, false, false, [ true, false, true, false, true, false ] ]);
is('нужные разделы', sections({ rules: [ { domain: [ 'geosite:a-!cn', 'ext:x.dat:b', 'c.example' ], ip: [ '!geoip:ru', 'geoip:!cn' ] } ] }), { 'geosite.dat': [ 'A-!CN' ], 'x.dat': [ 'B' ], 'geoip.dat': [ 'RU', 'CN' ] });
for (let rest in [ 'sub', 'vpn', 'direct' ]) {
	let x = build(doc, { ...base, own, rest });
	summary(x);
	fs.writefile(`/tmp/w/own-${rest}.json`, sprintf('%J', x));
}
is('метки', [ length(filter(c.outbounds, (o) => o.protocol in [ 'vless', 'freedom' ] && !o.streamSettings?.sockopt?.mark)), filter(c.outbounds, (o) => o.tag == 'aproxy-roof-wan')[0].streamSettings.sockopt.mark ], [ 1, null ]);

// sing-box
let sets = {}, conv = (x, o) => convert(x, { hosts, resolvers: [ '45.90.0.1' ], ipv6: true, probe: 'http://probe.example/x', ...(o ?? {}) }, (n) => { sets[n] = true; return n; });
let with_sets = (x) => { x.route.rule_set = map(keys(sets), (n) => ({ type: 'local', tag: n, format: 'source', path: '/tmp/set.json' })); return x; };
for (let rest in [ 'sub', 'vpn', 'direct' ])
	fs.writefile(`/tmp/w/sb-${rest}.json`, sprintf('%J', with_sets(conv(build(doc, { ...base, own, rest })))));
// Серверы не отвечают: в запасном конфиге к ним идёт только проверка связи
let rs = [ { action: 'vpn', on_fail: 'block', items: [ 'a.example' ] }, { action: 'vpn', items: [ 'b.example' ] }, { action: 'vpn', on_fail: 'direct', items: [ 'c.example' ] }, { action: 'block', items: [ 'd.example' ] } ];
for (let fail in [ 'provider', 'block', 'spare' ])
	for (let rest in [ 'sub', 'vpn' ]) {
		let x = build(doc, { ...base, own: compile(without_vpn(rs, fail), [], () => false), rest, fail }), tags = map(filter(x.outbounds, is_proxy), (p) => p.tag);
		is(`запасной конфиг: ${fail}, ${rest}`, [ filter(x.routing.rules, (r) => 'aproxy-roof-lan4' in (r.inboundTag ?? [ 'aproxy-roof-lan4' ]) && (r.balancerTag || r.outboundTag in tags)), map(filter(x.routing.rules, (r) => match(r.ruleTag ?? '', /^own/)), (r) => r.outboundTag) ],
			[ [], [ 'aproxy-roof-block', { provider: 'aproxy-roof-wan', block: 'aproxy-roof-block', spare: 'aproxy-roof-spare' }[fail], 'aproxy-roof-direct', 'aproxy-roof-block' ] ]);
		summary(x);
		fs.writefile(`/tmp/w/own-fail-${fail}-${rest}.json`, sprintf('%J', x));
		fs.writefile(`/tmp/w/sb-fail-${fail}-${rest}.json`, sprintf('%J', with_sets(conv(x))));
	}
let kinds = json(fs.readfile('/tmp/t/kinds.json'));
let neg = conv({ ...build(doc, { ...base, own, rest: 'sub' }), routing: { rules: [ { ip: [ 'geoip:!ru' ], outboundTag: 'aproxy-roof-wan' } ] } });
is('sing-box: geoip:!ru', filter(neg.route.rules, (r) => r.type == 'logical')[0]?.rules, [ { rule_set: [ 'geoip.dat:ru' ], invert: true } ]);
let sk = conv(test_config(kinds, map(servers(kinds), (s) => s.name), {}, false), { strict: true });
is('sing-box: виды серверов', map(filter(sk.outbounds, (o) => o.type != 'direct'), (o) => [ o.tag, o.type, o.transport?.type, !!o.tls?.reality ]),
	[ [ 'out0', 'vless', null, true ], [ 'out1', 'hysteria2', null, false ], [ 'out2', 'vless', 'xhttp', true ], [ 'out3', 'trojan', 'ws', false ], [ 'out4', 'shadowsocks', null, false ] ]);
is('sing-box: непереводимый сервер не подменён', filter(sk.route.rules, (r) => 'in5' in r.inbound), [ { inbound: [ 'in5' ], action: 'reject' } ]);
fs.writefile('/tmp/w/sb-kinds.json', sprintf('%J', sk));

// таймеры не копятся в памяти
uloop.init();
let rss = () => +match(fs.readfile('/proc/self/status'), /VmRSS:\s+([0-9]+)/)[1], left = 20000, first, step;
step = () => { let ballast = sprintf('%1000d', left); if (left == 19000) first = rss(); if (!--left) return uloop.end(); later(0, () => { ballast; step(); }); };
step(); uloop.run();
is('таймеры не держат память', rss() - first < 2000, true);
fs.writefile('/tmp/w/unit.json', sprintf('%J', c));
exit(bad ? 1 : 0);
