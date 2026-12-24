import os, re, socket, socketserver, ssl, struct, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

A = {  # имя: (IPv4, IPv6)
    'aproxy.net': ('45.90.2.1', None), 'sub.example': ('45.90.2.1', None), 'badcert.example': ('45.90.2.2', None),
    'n1.example': ('45.90.1.10', None), 'probe.example': ('45.90.3.5', None), 'mirror.yandex.ru': ('45.90.3.5', None), 'www.gstatic.com': ('45.90.3.5', None), 'speed.cloudflare.com': ('45.90.3.5', None),
    'loop.example': ('127.0.0.1', '::1'), 'lan.example': ('192.168.1.1', None),   # имена с адресами внутри дома
    'vpn.example': ('45.90.3.1', '2a0f:9000:3::1'), 'direct.example': ('45.90.3.2', '2a0f:9000:3::2'),
}


class Dns:
    def __init__(self):
        self.log = []
        for ip in ('45.90.0.1', '1.1.1.1', '2a0f:9000::1'):
            fam = socket.AF_INET6 if ':' in ip else socket.AF_INET
            u = socket.socket(fam, socket.SOCK_DGRAM); u.bind((ip, 53))
            t = socket.socket(fam, socket.SOCK_STREAM); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind((ip, 53)); t.listen(64)
            threading.Thread(target=self.udp, args=(ip, u), daemon=True).start()
            threading.Thread(target=self.tcp, args=(ip, t), daemon=True).start()

    def udp(self, ip, s):
        while True:
            q, a = s.recvfrom(4096)
            r = self.answer(ip, a[0], q)
            if r: s.sendto(r, a)

    def tcp(self, ip, s):
        while True:
            c, a = s.accept()
            threading.Thread(target=self.tcp1, args=(ip, c, a[0]), daemon=True).start()

    def tcp1(self, ip, c, src):
        with c:
            c.settimeout(20)
            try:
                while True:
                    h = c.recv(2, socket.MSG_WAITALL)
                    if len(h) < 2: return
                    r = self.answer(ip, src, c.recv(struct.unpack('!H', h)[0], socket.MSG_WAITALL))
                    if r: c.sendall(struct.pack('!H', len(r)) + r)
            except OSError:
                pass

    def answer(self, ip, src, q):
        try:
            n, i, labels = q[12], 12, []
            while q[i]:
                labels.append(q[i + 1:i + 1 + q[i]].decode()); i += q[i] + 1
            qt = struct.unpack('!H', q[i + 1:i + 3])[0]
        except Exception:
            return None
        name = '.'.join(labels).lower()
        self.log.append((time.time(), ip, src, name, qt))
        rr = b''
        v4, v6 = A.get(name, (None, None))
        if qt == 1 and v4: rr = socket.inet_aton(v4)
        if qt == 28 and v6: rr = socket.inet_pton(socket.AF_INET6, v6)
        if qt == 16 and name in A: rr = b'\x04test'
        ans = b'\xc0\x0c' + struct.pack('!HHIH', qt, 1, 5, len(rr)) + rr if rr else b''
        code = 0 if name in A else 3
        return q[:2] + struct.pack('!HHHHH', 0x8180 | code, 1, 1 if ans else 0, 0, 0) + q[12:i + 5] + ans

    def asked(self, name, since, ip=None):
        return [x for x in self.log if x[0] >= since and x[3] == name and (ip is None or x[1] == ip)]


class Site(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def do_GET(self):
        path = re.sub(r'^http://[^/]+', '', self.path)   # запросы проверки связи приходят как к прокси
        if len(self.headers.get_all('Host') or []) != 1: self.send_error(400); return
        if path.endswith('/Contents-all.gz'): path = '/big1'
        if path.startswith('/__down'): path = '/big25'
        if path == '/generate_204':
            self.send_response(204); self.send_header('Content-Length', '0'); self.end_headers(); return
        if path.startswith('/big'):
            n = int(path[4:] or 100) * 1048576
            self.send_response(200); self.send_header('Content-Length', str(n)); self.end_headers()
            b = bytes(1048576)
            for _ in range(n // len(b)): self.wfile.write(b)
            return
        b = self.client_address[0].replace('::ffff:', '').encode()
        self.send_response(200); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    do_HEAD = do_GET
    def log_message(self, *a): pass


class Server(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 128
    def handle_error(self, *a): pass


class Server6(Server):
    address_family = socket.AF_INET6


def sites():
    for ip in ('45.90.3.1', '45.90.3.2', '45.90.3.5', '2a0f:9000:3::1', '2a0f:9000:3::2'):
        s = (Server6 if ':' in ip else Server)((ip, 80), Site)
        threading.Thread(target=s.serve_forever, daemon=True).start()
        u = socket.socket(socket.AF_INET6 if ':' in ip else socket.AF_INET, socket.SOCK_DGRAM); u.bind((ip, 9999))
        def echo(u=u):
            while True:
                _, a = u.recvfrom(2048); u.sendto(a[0].encode(), a)
        threading.Thread(target=echo, daemon=True).start()


class Panel:
    def __init__(self, files):
        self.files = files            # папка aproxy.net
        self.down = False
        self.from_ip = {}             # кто что скачивал
        self.sub, self.routing = '[]', None
        self.sub_headers, self.paths = {}, []
        # active, expired, gone, bad, off
        self.panel, self.token, self.places, self.hwids = 'active', 'secret-link-1', 2, {'phone'}
        self.panel_expire = 1801483200  # 01.02.2027

    def subscription(self, path, h):
        """https://docs.rw/features/hwid-device-limit"""
        self.sub_headers = {k.lower(): v for k, v in h.items()}; self.paths.append(path)
        ready = path.endswith('/json'); path = path.removesuffix('/json')
        hw = self.sub_headers.get('x-hwid', '')
        out = {'x-hwid-active': 'true', 'Profile-Update-Interval': '2', 'Subscription-Userinfo': f'upload=0; download=5; total=0; expire={1700000000 if self.panel == "expired" else self.panel_expire}'}
        if self.routing: out['routing'] = self.routing
        if self.panel == 'off': return 502, b'', {}
        if self.panel == 'gone' or path != '/s/' + self.token: return 404, b'', {}
        if not re.fullmatch(r'[a-zA-Z0-9=-]{10,64}', hw): return 404, b'', {**out, 'x-hwid-not-supported': 'true'}
        if hw not in self.hwids and len(self.hwids) >= self.places: return 200, b'[]', {**out, 'x-hwid-max-devices-reached': 'true', 'x-hwid-limit': 'true'}
        self.hwids.add(hw)
        # незнакомому клиенту список ссылок, конфиги по адресу /json
        if self.panel == 'bad' or not ready: return 200, b'dmxlc3M6Ly8=', out
        return 200, self.sub.encode(), out

    def serve(self, cert, badcert):
        panel = self
        class H(BaseHTTPRequestHandler):
            protocol_version = 'HTTP/1.1'
            def go(self):
                if self.path.startswith('/s/'):
                    code, out, hd = panel.subscription(self.path, self.headers)
                else:
                    panel.from_ip.setdefault(self.path, []).append(self.client_address[0])
                    f = os.path.realpath(panel.files + self.path)
                    ok = f.startswith(panel.files + '/') and os.path.isfile(f) and not panel.down
                    code, hd = (200, {'ETag': '"%x"' % os.stat(f).st_mtime_ns}) if ok else (404, {})
                    out = open(f, 'rb').read() if ok else b''
                self.send_response(code)
                for k, v in hd.items(): self.send_header(k, v)
                if code not in (204, 304): self.send_header('Content-Length', str(len(out)))
                self.end_headers()
                if self.command != 'HEAD' and code not in (204, 304): self.wfile.write(out)
            do_GET = do_HEAD = go
            def log_message(self, *a): pass
        for ip, c in (('45.90.2.1', cert), ('45.90.2.2', badcert)):
            s = Server((ip, 443), H)
            x = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); x.load_cert_chain(*c); x.set_alpn_protocols(['http/1.1'])   # без ALPN ответ короче, чем нужно REALITY
            s.socket = x.wrap_socket(s.socket, server_side=True, do_handshake_on_connect=False)
            threading.Thread(target=s.serve_forever, daemon=True).start()


class Freeze:
    def __init__(self, ip, to, limit):
        self.limit, self.to = limit, to
        self.s = socket.socket(); self.s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); self.s.bind((ip, 443)); self.s.listen(128)
        threading.Thread(target=self.loop, daemon=True).start()
    def loop(self):
        while True:
            try: c, _ = self.s.accept()
            except OSError: return
            threading.Thread(target=self.one, args=(c,), daemon=True).start()
    def one(self, c):
        try: u = socket.create_connection((self.to, 443), 5)
        except OSError: c.close(); return
        def pump(a, b, limit):
            n = 0
            try:
                while True:
                    d = a.recv(16384)
                    if not d: break
                    n += len(d)
                    if limit and n > limit: time.sleep(600); break
                    b.sendall(d)
            except OSError: pass
            for x in (a, b):
                try: x.close()
                except OSError: pass
        threading.Thread(target=pump, args=(c, u, 0), daemon=True).start(); pump(u, c, self.limit)
    def stop(self): self.s.shutdown(2); self.s.close()
