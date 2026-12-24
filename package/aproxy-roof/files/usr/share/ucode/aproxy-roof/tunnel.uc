// Интерфейс OpenWrt из файла .conf WireGuard или AmneziaWG: apr_wg0, apr_awg0.
// В журнал и на страницу ключи не попадают.
'use strict';

import * as fs from 'fs';
import { full, is_host } from 'aproxy-roof.util';

export const TUNNELS = [ 'apr_wg0', 'apr_awg0' ];
const INTS = [ 'jc', 'jmin', 'jmax', 's1', 's2', 's3', 's4' ], RANGES = [ 'h1', 'h2', 'h3', 'h4' ], PACKETS = [ 'i1', 'i2', 'i3', 'i4', 'i5' ];

let is_key = (s) => full(s, /^[A-Za-z0-9+\/]{43}=$/s);
let number = (s, max) => full(s, /^[0-9]{1,5}$/s) && +s <= max;

function is_net(s) {
	let m = match(s, /^([^\/]+)(\/([0-9]{1,3}))?$/s), a = m ? iptoarr(m[1]) : null;
	return !!a && (m[3] == null || +m[3] <= length(a) * 8);
}

// -> { proto, iface: {}, peer: {} } или null
export function parse_conf(text) {
	if (type(text) != 'string' || length(text) > 65536 || index(text, '\0') >= 0)
		return null;
	let now, part = { interface: {}, peer: {} }, peers = 0;
	for (let l in split(text, '\n')) {
		l = trim(replace(l, /#.*$/, ''));
		if (!length(l))
			continue;
		let m = match(l, /^\[([A-Za-z]+)\]$/);
		if (m) {
			now = lc(m[1]);
			if (!(now in [ 'interface', 'peer' ]) || now == 'peer' && ++peers > 1)
				return null;
			continue;
		}
		m = match(l, /^([A-Za-z0-9]+)[ \t]*=[ \t]*(.*)$/);
		if (!m || !now)
			return null;
		let k = lc(m[1]);
		// Address и AllowedIPs можно писать несколько раз
		part[now][k] = k in [ 'address', 'allowedips' ] && part[now][k] ? part[now][k] + ',' + m[2] : m[2];
	}
	let i = part.interface, p = part.peer, awg = false;
	let nets = (s) => filter(map(split(s ?? '', ','), (x) => trim(x)), length);
	let end = match(p.endpoint ?? '', /^(\[([0-9a-fA-F:.]+)\]|([^:]+)):([0-9]+)$/s), host = end?.[2] ?? end?.[3];
	if (!is_key(i.privatekey) || !is_key(p.publickey) || p.presharedkey && !is_key(p.presharedkey) ||
	    !end || !(end[2] ? iptoarr(host) : is_host(host)) || !number(end[4], 65535) || !+end[4] ||
	    !length(nets(i.address)) || length(filter([ ...nets(i.address), ...nets(p.allowedips) ], (x) => !is_net(x))) ||
	    i.mtu && !(number(i.mtu, 9000) && +i.mtu >= 576) || p.persistentkeepalive && lc(p.persistentkeepalive) != 'off' && !number(p.persistentkeepalive, 65535))
		return null;
	let iface = { private_key: i.privatekey, addresses: nets(i.address), ...(i.mtu ? { mtu: i.mtu } : {}) };
	for (let k in [ ...INTS, ...RANGES, ...PACKETS ]) {
		if (!length(i[k]))
			continue;
		if (!(k in INTS ? number(i[k], 65535) : k in RANGES ? full(i[k], /^[0-9]{1,10}(-[0-9]{1,10})?$/s) : full(i[k], /^(<[a-z]+( [0-9a-fA-Fx]+)?>)+$/s)))
			return null;
		awg = true;
		iface['awg_' + k] = i[k];
	}
	return { proto: awg ? 'amneziawg' : 'wireguard', iface, peer: {
		public_key: p.publickey, ...(p.presharedkey ? { preshared_key: p.presharedkey } : {}), endpoint_host: host, endpoint_port: end[4],
		allowed_ips: length(nets(p.allowedips)) ? nets(p.allowedips) : [ '0.0.0.0/0', '::/0' ],
		// Маршруты ставит сама служба
		route_allowed_ips: '0', persistent_keepalive: number(p.persistentkeepalive, 65535) ? p.persistentkeepalive : '25' } };
};

export function remove(cfg, name) {
	if (!(name in TUNNELS) || !cfg.get('network', name))
		return false;
	let old = [];
	for (let t in [ 'wireguard_', 'amneziawg_' ])
		cfg.foreach('network', t + name, (s) => { push(old, s['.name']); });
	for (let s in [ ...old, name ])
		cfg.delete('network', s);
	return true;
};

// -> { ok, name } или { ok: false, error }
export function add(cfg, text) {
	let c = parse_conf(text);
	if (!c)
		return { ok: false, error: 'conf' };
	let awg = c.proto == 'amneziawg', name = awg ? 'apr_awg0' : 'apr_wg0';
	if (!fs.access(`/lib/netifd/proto/${c.proto}.sh`))
		return { ok: false, error: awg ? 'no_awg' : 'no_wg' };
	cfg.unload('network');
	cfg.load('network');
	remove(cfg, name);
	cfg.set('network', name, 'interface');
	cfg.set('network', name, 'proto', c.proto);
	for (let k, v in c.iface)
		cfg.set('network', name, k, v);
	let peer = cfg.add('network', c.proto + '_' + name);
	for (let k, v in c.peer)
		cfg.set('network', peer, k, v);
	return cfg.commit('network') ? { ok: true, name } : { ok: false, error: 'other' };
};
