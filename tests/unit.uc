// Проверки без роутера.
'use strict';

import * as fs from 'fs';
import { clean_url, host } from 'aproxy-roof.sub';
import { build, names, probe_url, pick, servers, test_config, test_names, endpoints, find } from 'aproxy-roof.xconf';
import { parse_time, parse_sub, is_host, full } from 'aproxy-roof.util';
import { lookup } from 'aproxy-roof.resolve';
import { later } from 'aproxy-roof.http';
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
is('входы только наши', map(c.inbounds, (i) => i.listen), [ '127.0.0.1', '127.0.0.1', '::1', '::1', '127.0.0.1' ]);
is('без IPv6 на роутере', map(build(doc, { no6: true, domains: [ 'aproxy.net' ] }).inbounds, (i) => i.listen), [ '127.0.0.1', '127.0.0.1', '127.0.0.1' ]);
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

// таймеры не копятся в памяти
uloop.init();
let rss = () => +match(fs.readfile('/proc/self/status'), /VmRSS:\s+([0-9]+)/)[1], left = 20000, first, step;
step = () => { let ballast = sprintf('%1000d', left); if (left == 19000) first = rss(); if (!--left) return uloop.end(); later(0, () => { ballast; step(); }); };
step(); uloop.run();
is('таймеры не держат память', rss() - first < 2000, true);
fs.writefile('/tmp/w/unit.json', sprintf('%J', c));
exit(bad ? 1 : 0);
