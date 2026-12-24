"""Стенд: сеть в своём netns, OpenWrt 25.12 в QEMU, проверки. Запускать через stand/run.sh."""
import atexit, difflib, json, os, re, shutil, signal, socket, subprocess, sys, threading, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT + '/stand')
import fake

C, RUN = ROOT + '/.cache', ROOT + '/.run'
VER = dict(re.findall(r'^(\w+)=(\S+)$', open(ROOT + '/tools/versions').read(), re.M))
XRAY = f'{C}/geo/xray'
KEEP = '-k' in sys.argv
# -a: ARM (Cortex-A53) в эмуляторе, -a32: 32 бита (Cortex-A15)
ARM32 = '-a32' in sys.argv; ARM = '-a' in sys.argv or ARM32
ARCH, IMG, SLOW = ('arm_cortex-a15_neon-vfpv4', 'base-arm32.img', 5) if ARM32 else ('aarch64_cortex-a53', 'base-arm.img', 5) if ARM else ('x86_64', 'base.img', 1)
ONLY = sys.argv[sys.argv.index('-t') + 1].split(',') if '-t' in sys.argv else None
procs, results, measures = [], [], []


def sh(cmd, check=True, timeout=120, **k):
    r = subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True, text=True, timeout=timeout * SLOW, **k)
    if check and r.returncode: raise RuntimeError(f'{cmd}\n{r.stdout[-1500:]}{r.stderr[-1500:]}')
    return r.stdout if check else r
def spawn(cmd, log):
    p = subprocess.Popen(cmd, stdout=open(f'{RUN}/{log}', 'w'), stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL); procs.append(p); return p
def say(*a): print(*a, flush=True)
def wait(what, fn, sec=60, step=0.5):
    sec *= SLOW; end, last = time.time() + sec, ''
    while time.time() < end:
        try:
            v = fn()
            if v: return v
        except (RuntimeError, OSError, subprocess.TimeoutExpired, KeyError, TypeError, ValueError) as e: last = str(e)[-300:]
        time.sleep(step)
    raise AssertionError(f'не дождались за {sec} с: {what} {last}')


def network():
    sh('''set -e
mount -t tmpfs t /run; mkdir -p /run/netns; ip link set lo up
echo "nameserver 192.168.1.1" > /run/stand-resolv; T=$(readlink -m /etc/resolv.conf); case $T in /run/*) mkdir -p "${T%/*}"; touch "$T";; esac; mount --bind /run/stand-resolv "$T"
sysctl -qw net.ipv6.conf.default.accept_dad=0 net.ipv6.conf.all.accept_dad=0
for b in br-wan br-lan; do ip link add $b type bridge; ip link set $b up; done
sysctl -qw net.ipv6.conf.br-lan.disable_ipv6=1
for t in wan lan; do ip tuntap add tap-$t mode tap; ip link set tap-$t master br-$t up; done
ip addr add 45.90.0.1/24 dev br-wan; ip addr add 2a0f:9000::1/64 dev br-wan nodad
ip route add 2a0f:9000:10::/64 via 2a0f:9000::2
ip link add inet0 type dummy; ip link set inet0 up
for a in 1.1.1.1 45.90.1.10 45.90.1.11 45.90.1.20 45.90.1.21 45.90.2.1 45.90.2.2 45.90.3.1 45.90.3.2 45.90.3.5 45.90.9.9; do ip addr add $a/32 dev inet0; done
for a in 3::1 3::2 9::9; do ip addr add 2a0f:9000:$a/128 dev inet0 nodad; done
ip link add wgx type wireguard; ip addr add 10.77.0.1/24 dev wgx
ip netns add home; ip link add veth-h type veth peer name eth0 netns home; ip link set veth-h master br-lan up
ip -n home link set lo up; ip -n home link set eth0 up
ip -n home addr add 192.168.1.100/24 dev eth0; ip -n home route add default via 192.168.1.1
ip -n home addr add 2a0f:9000:10::100/64 dev eth0 nodad; ip -n home -6 route add default via 2a0f:9000:10::1''')


def wg(*a, inp=None):   # wg из пакета OpenWrt
    return subprocess.run([f'{C}/rootfs/lib/ld-musl-x86_64.so.1', '--library-path', f'{C}/rootfs/lib:{C}/rootfs/usr/lib', f'{C}/tools/wg/usr/bin/wg', *a], input=inp, capture_output=True, text=True, check=True).stdout.strip()


def certs():   # RSA: REALITY нужен длинный сертификат
    d = RUN + '/tls'; os.makedirs(d, exist_ok=True)
    sh(f'''cd {d}; set -e
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 30 -keyout ca.key -out ca.pem -subj "/CN=Aproxy stand CA" 2>/dev/null
mk() {{ openssl req -newkey rsa:2048 -nodes -keyout $1.key -out $1.csr -subj "/CN=$2" 2>/dev/null
printf "subjectAltName=$3" > $1.ext; openssl x509 -req -in $1.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -extfile $1.ext -out $1.pem 2>/dev/null; }}
mk good aproxy.net DNS:aproxy.net,DNS:sub.example; mk bad other.example DNS:other.example''')
    return (d + '/good.pem', d + '/good.key'), (d + '/bad.pem', d + '/bad.key')


def build(out, **env):
    sh([ROOT + '/tools/build.sh'], env={**os.environ, 'SINGBOX_FROM': 'https://aproxy.net/sb', 'GEO_FROM': 'https://aproxy.net/aproxy-roof', 'OUT': out, **env}, timeout=600)


# Репозиторий OpenWrt
KEY = RUN + '/apk.key'
MIRROR = f'{RUN}/www/mirror'
def index(): sh(f'cd {MIRROR} && {C}/tools/apk mkndx --allow-untrusted --sign-key {KEY} -o packages.adb *.apk')
def pkg(name, ver, files, *more):
    o = f'{MIRROR}/{name}-{ver}-r1.apk'
    sh(['unshare', '-r', C + '/tools/apk', 'mkpkg', '-F', files, '-o', o, '--sign-key', KEY, '-I', 'name:' + name, '-I', f'version:{ver}-r1', '-I', 'arch:noarch', *more]); return o
def xray(ver, broken=False, need=''):
    """Новый Xray в репозитории OpenWrt: тот же, но под другим номером. broken: конфиг хвалит, а работать не умеет."""
    d = f'{RUN}/xray-{ver}'; os.makedirs(d)
    sh(f'{C}/tools/apk extract --allow-untrusted --no-chown --destination {d} {C}/pkgs/{ARCH}/xray-core-{VER["XRAY"]}-r*.apk')
    if broken: open(d + '/usr/bin/xray', 'w').write('#!/bin/sh\n[ "$2" = -test ] && exit 0\n[ "$1" = version ] && exit 0\nexec sleep 1000\n')
    f = pkg('xray-core', ver, d, '-I', f'depends:ca-bundle libc {need}'.strip()); index(); return f


UUID = '6ba7b810-9dad-11d1-80b4-00c04fd430c8'
class Vpn:
    def __init__(self):
        o = sh([XRAY, 'x25519']); self.priv, self.pub = [l.split(': ')[1] for l in o.splitlines()[:2]]; self.p = {}
    def start(self, *ips):
        for ip in ips or ('45.90.1.10', '45.90.1.11'):
            free = lambda tag, via, st: {'tag': tag, 'protocol': 'freedom', 'sendThrough': via, 'streamSettings': {'sockopt': {'domainStrategy': st}}}
            c = {'log': {'loglevel': 'error'}, 'dns': {'servers': ['45.90.0.1']},
                 'inbounds': [{'listen': ip, 'port': 443, 'protocol': 'vless', 'settings': {'decryption': 'none', 'clients': [{'id': UUID, 'flow': 'xtls-rprx-vision'}]},
                   'streamSettings': {'network': 'raw', 'security': 'reality', 'realitySettings': {'target': '45.90.2.1:443', 'serverNames': ['aproxy.net'], 'privateKey': self.priv, 'shortIds': ['00']}}}],
                 'outbounds': [free('v4', '45.90.9.9', 'UseIPv4'), free('v6', '2a0f:9000:9::9', 'UseIPv6')],
                 'routing': {'rules': [{'ip': ['::/0'], 'outboundTag': 'v6'}]}}
            json.dump(c, open(f'{RUN}/server-{ip}.json', 'w'))
            self.p[ip] = spawn([XRAY, 'run', '-c', f'{RUN}/server-{ip}.json'], f'server-{ip}.log')
    def stop(self):
        for p in self.p.values(): p.kill(); p.wait()
        for f in getattr(self, 'f', []): f.stop()
        self.p, self.f = {}, []
    def freeze(self, limit=92000):
        self.stop(); self.start('45.90.1.20', '45.90.1.21'); self.f = [fake.Freeze('45.90.1.10', '45.90.1.20', limit), fake.Freeze('45.90.1.11', '45.90.1.21', limit)]


def subscription(pub, **o):
    def out(tag, addr):
        return {'tag': tag, 'protocol': 'vless', 'settings': {'vnext': [{'address': addr, 'port': 443, 'users': [{'id': UUID, 'encryption': 'none', 'flow': 'xtls-rprx-vision'}]}]},
                'streamSettings': {'network': 'raw', 'security': 'reality', 'realitySettings': {'serverName': 'aproxy.net', 'fingerprint': 'chrome', 'publicKey': pub, 'shortId': '00'}}}
    # Отдельные серверы, последний не отвечает.
    one = [{'remarks': n, 'dns': {'servers': ['tcp://1.1.1.1']}, 'inbounds': [], 'outbounds': [out('proxy', a), {'tag': 'direct', 'protocol': 'freedom'}],
            'routing': {'rules': [{'ip': ['geoip:private'], 'outboundTag': 'direct'}, {'domain': ['domain:direct.example'], 'outboundTag': 'direct'}, {'network': 'tcp,udp', 'outboundTag': 'proxy'}]}}
           for n, a in (('Germany 🇩🇪', 'n1.example'), ('Germany HY2 🇩🇪', '45.90.1.11'), ('Germany Packet-Up  🇩🇪', 'n1.example'), ('Sweden 🇸🇪', '45.90.1.11'), ('Finland HY2 🇫🇮', '45.90.1.77'))]
    return json.dumps([{'remarks': 'Авто', **o.get('extra', {}),
        'dns': {'servers': ['tcp://1.1.1.1', {'address': 'localhost', 'domains': ['domain:direct.example']}], 'tag': 'dns-in'},
        'inbounds': [{'tag': 'socks', 'listen': '0.0.0.0', 'port': 10808, 'protocol': 'socks'}],
        'outbounds': [out('proxy-1', o.get('server', 'n1.example')), out('proxy-2', o.get('server', '45.90.1.11')), {'tag': 'direct', 'protocol': 'freedom'}, {'tag': 'block', 'protocol': 'blackhole'}],
        'burstObservatory': {'subjectSelector': ['proxy'], 'pingConfig': {'destination': 'http://probe.example/generate_204', 'interval': '20s', 'sampling': 2, 'timeout': '4s'}},
        'routing': {'domainStrategy': 'IPIfNonMatch', 'balancers': [{'tag': 'auto', 'selector': ['proxy'], 'strategy': {'type': 'leastPing'}, 'fallbackTag': 'proxy-1'}],
          'rules': [{'inboundTag': ['dns-in'], 'balancerTag': 'auto'}, {'ip': ['geoip:private'], 'outboundTag': 'direct'},
                    {'inboundTag': ['socks'], 'domain': ['domain:vpn.example', 'geosite:youtube', 'geosite:telegram', 'geosite:openai', 'geosite:google'], 'balancerTag': 'auto'},
                    {'ip': ['45.90.3.1', '2a0f:9000:3::1', 'geoip:telegram'], 'balancerTag': 'auto'},
                    {'domain': ['geosite:category-ads-all'], 'outboundTag': 'block'}, {'network': 'tcp,udp', 'outboundTag': 'direct'}]}}, *one], ensure_ascii=False)


SSH = ['ip', 'netns', 'exec', 'home', 'ssh', '-F', '/dev/null', '-i', RUN + '/ssh', '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=/dev/null', '-o', 'LogLevel=ERROR',
       '-o', 'ConnectTimeout=4', 'root@192.168.1.1']
def r(cmd, check=True, timeout=60): return sh(SSH + [cmd], check, timeout)
def home(cmd, check=True, timeout=30): return sh(['ip', 'netns', 'exec', 'home', 'sh', '-c', cmd], check, timeout)

class Router:
    def boot(self, disk, serial=RUN + '/serial'):
        if os.path.exists(serial): os.unlink(serial)
        self.p = spawn([*([*(['qemu-system-arm', '-M', 'virt', '-cpu', 'cortex-a15'] if ARM32 else ['qemu-system-aarch64', '-M', 'virt', '-cpu', 'cortex-a53']), '-accel', 'tcg,thread=multi', '-kernel', C + ('/kernel-arm32' if ARM32 else '/kernel-arm'), '-append', 'root=/dev/vda2 rootwait console=ttyAMA0']
              if ARM else ['qemu-system-x86_64', '-enable-kvm', '-cpu', 'host']), '-smp', '2', '-m', os.environ.get('MEM', '256'), '-display', 'none', '-monitor', 'none',
            '-drive', f'file={disk},format=qcow2,if=virtio', '-serial', f'unix:{serial},server=on,wait=off', '-qmp', f'unix:{RUN}/qmp,server=on,wait=off',
            '-netdev', 'tap,id=l,ifname=tap-lan,script=no,downscript=no', '-device', 'virtio-net-pci,netdev=l,mac=52:54:00:aa:00:01',
            '-netdev', 'tap,id=w,ifname=tap-wan,script=no,downscript=no', '-device', 'virtio-net-pci,netdev=w,mac=52:54:00:aa:00:02'], 'qemu.log')
    def disk(self, path):   # второй диск на ходу
        c = sh(['qemu-img', 'create', '-q', '-f', 'raw', path, '400M']); sh(['mkfs.ext4', '-q', path])
        s = socket.socket(socket.AF_UNIX); s.connect(RUN + '/qmp'); f = s.makefile('rw'); f.readline()
        for x in ({'execute': 'qmp_capabilities'}, {'execute': 'blockdev-add', 'arguments': {'node-name': 'extra', 'driver': 'raw', 'file': {'driver': 'file', 'filename': path}}},
                  {'execute': 'device_add', 'arguments': {'driver': 'virtio-blk-pci', 'drive': 'extra', 'id': 'extra'}}):
            f.write(json.dumps(x) + '\n'); f.flush(); r = f.readline()
            while '"event"' in r: r = f.readline()
            assert '"error"' not in r, r
        s.close()
    def off(self):
        r('sync; poweroff', False)
        try: self.p.wait(40)
        except subprocess.TimeoutExpired: self.p.kill(); self.p.wait()
    def ready(self): wait('ssh', lambda: r('[ ! -x /etc/init.d/aproxy-roof ] || ubus list aproxy-roof', timeout=6) or True, 90, 1)   # ssh поднимается раньше службы

def prepare_image():
    """Один раз: чистый образ + адреса, ключ ssh, тестовый CA, местное зеркало пакетов ядра. Остальное как у всех."""
    img = RUN + '/base.qcow2'
    sh(f'ssh-keygen -q -t ed25519 -N "" -f {RUN}/ssh')
    src = f'{C}/{IMG}'
    if ARM32:   # на образе свободно 59 МБ, установщику нужно 65
        sh(f'cp {src} {RUN}/big.img && truncate -s +128M {RUN}/big.img && /usr/sbin/sfdisk -q --relocate gpt-bak-std {RUN}/big.img && echo ", +" | /usr/sbin/sfdisk -q --no-reread -N 2 {RUN}/big.img')
        src = RUN + '/big.img'
    sh(f'qemu-img convert -O qcow2 {src} {img}')
    R = Router(); R.boot(img)
    s = socket.socket(socket.AF_UNIX); wait('serial', lambda: not s.connect(RUN + '/serial') or True, 10); s.settimeout(3)
    log = b''
    def expect(x, sec):
        nonlocal log
        end = time.time() + sec
        while time.time() < end:
            try: log += s.recv(65536)
            except socket.timeout: s.sendall(b'\n')
            if x in log: log = b''; return
        raise AssertionError('консоль: ' + log[-600:].decode(errors='replace'))
    expect(b'root@OpenWrt', 90 * SLOW)
    pub = open(RUN + '/ssh.pub').read().strip()
    # Через консоль только ключ, на эмуляторе она теряет символы
    def drain():   # иначе буфер заполнится и роутер остановится
        while True:
            try:
                if not s.recv(65536): return
            except socket.timeout: pass
            except OSError: return
    threading.Thread(target=drain, daemon=True).start()
    def key():
        s.sendall(f"\necho '{pub}' > /etc/dropbear/authorized_keys\n".encode()); time.sleep(2)
        return r('uptime', timeout=6)
    wait('ssh', key, 90, 1)
    arch = f"sed -i 's/^DISTRIB_ARCH=.*/DISTRIB_ARCH={ARCH}/' /etc/openwrt_release; echo {ARCH} >> /etc/apk/arch" if ARM and not ARM32 else ''   # образ под ARMv8, пакеты под Cortex-A53
    r(f"""set -e
cat >> /etc/ssl/certs/ca-certificates.crt <<'E'
{open(RUN + '/tls/ca.pem').read().strip()}
E
cat > /etc/apk/keys/stand-mirror.pem <<'E'
{open(RUN + '/apk.pem').read().strip()}
E
echo https://aproxy.net/mirror/packages.adb > /etc/apk/repositories.d/distfeeds.list
{arch}
uci batch <<E
set network.wan.proto=static
set network.wan.ipaddr=45.90.0.2
set network.wan.netmask=255.255.255.0
set network.wan.gateway=45.90.0.1
add_list network.wan.dns=45.90.0.1
set network.wan6.proto=static
set network.wan6.ip6addr=2a0f:9000::2/64
set network.wan6.ip6gw=2a0f:9000::1
set network.lan.ip6addr=2a0f:9000:10::1/64
delete network.lan.ip6assign
set system.ntp.enabled=0
commit
E
service sysntpd disable
[ "$(uci get network.wan.ipaddr)" = 45.90.0.2 ]
sync""")
    r('service network restart', False)
    time.sleep(6)
    R.ready(); measures.append(('чистый OpenWrt: свободно памяти, МБ', free_mem())); measures.append(('чистый OpenWrt: свободно места, МБ', free_disk()))
    R.off()

def free_mem(): return int(r("awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo"))
def free_disk(): return int(r("sync; df -Pk /overlay | awk 'NR==2{print int($4/1024)}'"))
def rss(pat): return sum(int(x) for x in r(f"for p in $(pgrep -f '{pat}'); do awk '/VmRSS/{{print $2}}' /proc/$p/status; done").split()) / 1024
def st(): return json.loads(r('ubus call aproxy-roof status'))
def state(s, sec=60):
    now = []
    def look(): now[:] = [st()['state']]; return now[0] == s
    try: return wait('состояние ' + s, look, sec)
    except AssertionError as e: raise AssertionError(f'{e}, сейчас {now}')
def get(host, v=4, path=''): return home(f'curl -{v} -sS -m 8 http://{host}/{path}').strip()
def udp(host, v=4):
    fam = 'AF_INET6' if v == 6 else 'AF_INET'
    return home(f'''python3 -Ic 'import socket;s=socket.socket(socket.{fam},socket.SOCK_DGRAM);s.settimeout(5);s.sendto(b"x",("{host}",9999));print(s.recvfrom(99)[0].decode())' ''').strip()
def quic(ip, name): return home(f'{C}/tools/quic client {ip}:443 {name}').strip()
def wan(on): sh(f'ip link set tap-wan {"up" if on else "down"}')
VPN4, WAN4, HOME6 = '45.90.9.9', '45.90.0.2', '2a0f:9000:10::100'
def eq(a, b, what=''):
    if a != b and isinstance(a, str) and a.count('\n') > 5: raise AssertionError(what + ':\n' + '\n'.join(difflib.unified_diff(b.split('\n'), a.split('\n'), 'надо', 'есть', 'x', 'y', 0, ''))[:1500])
    assert a == b, f'{what}: есть {a!r}, надо {b!r}'
def direct_ok():
    eq(get('vpn.example'), WAN4, 'напрямую'); eq(get('direct.example'), WAN4, 'напрямую')
def net_state(): return r('nft list ruleset | sed "s/packets [0-9]* bytes [0-9]*//"; ip rule; ip -6 rule; ip route show table all | sort; ip -6 route show table all | sed "s/expires.*//" | sort; uci export firewall; uci export network; uci export dhcp; sort /etc/passwd /etc/group')


tests = []
NEED = ('install', 'connect')
def test(fn): tests.append(fn); return fn

def main():
    global panel, dns, vpn, before
    if ONLY and (bad := set(ONLY) - {x.__name__ for x in tests}): sys.exit(f'нет таких проверок: {", ".join(bad)}')
    for d in (RUN,): shutil.rmtree(d, ignore_errors=True); os.makedirs(d, mode=0o700)
    sh(f'openssl ecparam -name prime256v1 -genkey -noout -out {KEY}; openssl ec -in {KEY} -pubout -out {RUN}/apk.pem 2>/dev/null')
    say('сборка…'); out = RUN + '/out'; build(out)
    www = RUN + '/www'; os.makedirs(MIRROR); os.makedirs(www + '/lists'); os.makedirs(www + '/sb'); [os.link(f'{C}/dl/sb/{f}', f'{www}/sb/{f}') for f in os.listdir(C + '/dl/sb') if f.endswith('.tar.gz')]; shutil.copytree(out, www + '/aproxy-roof')
    for k in (f'{C}/pkgs/{a}' for a in ({ARCH, 'aarch64_generic'} if ARM and not ARM32 else {ARCH})):
        for f in os.listdir(k):
            shutil.copy(f'{k}/{f}', www + '/mirror/')
    # Зависимость для нового Xray
    dep = RUN + '/dep'; os.makedirs(dep + '/usr/share/stand-dep'); open(dep + '/usr/share/stand-dep/ok', 'w').close(); pkg('stand-dep', '1.0', dep); index()
    network(); good, bad = certs()
    dns = fake.Dns(); fake.sites(); [spawn([C + '/tools/quic', 'server', ip + ':443', *good], 'quic.log') for ip in ('45.90.3.1', '45.90.3.2')]; panel = fake.Panel(www); panel.serve(good, bad); vpn = Vpn(); vpn.start(); panel.sub = subscription(vpn.pub)
    say('образ…'); prepare_image()
    sh(f'qemu-img create -q -f qcow2 -b {RUN}/base.qcow2 -F qcow2 {RUN}/disk.qcow2')
    R = Router(); R.boot(RUN + '/disk.qcow2'); R.ready(); panel.router_vm = R
    wait('сеть роутера', lambda: get('vpn.example') == WAN4); time.sleep(6 * SLOW); before = net_state()
    failed = 0
    for t in tests:
        if ONLY and t.__name__ not in ONLY and t.__name__ not in NEED: continue
        t0 = time.time()
        try: t(); ok, why = True, ''
        except Exception as e: ok, why = False, f'{type(e).__name__}: {e}'
        results.append((ok, t.__doc__, why)); failed += not ok
        why = why[:1800]; say(f'{"ok  " if ok else "FAIL"} {t.__doc__} ({time.time() - t0:.0f} с)' + (f'\n     {why}' if why else ''))
        if not ok:
            open(f'{RUN}/fail-{t.__name__}.log', 'w').write(r('logread | grep -v dropbear | tail -n 150; wg show all endpoints; wg show all latest-handshakes; ip rule; ip route show table 892; ubus call aproxy-roof status; nft list table inet aproxy-roof; nft list table inet guard_aproxy-roof; cat /tmp/run/aproxy-roof/test.log', False).stdout)
            if t.__name__ in NEED: break
            wan(True); panel.panel = 'active'; r('ubus call aproxy-roof refresh', False)
    say('\nИзмерения:'); [say(f'  {k}: {v}') for k, v in measures]
    if KEEP:
        r("echo -e 'stand\\nstand' | passwd root", False)
        spawn(['ip', 'netns', 'exec', 'home', 'socat', f'UNIX-LISTEN:{RUN}/luci.sock,fork', 'TCP:192.168.1.1:80'], 'luci.log')
        open(RUN + '/ready', 'w').close()
        say('стенд работает: http://127.0.0.1:8099 (root / stand). Команды: .run/cmd'); console()
    say(f'\nпроверок: {len(results)}, не прошло: {failed}')
    return 1 if failed else 0


def console():
    """-k: выполняет строки Python из .run/cmd (для ручной проверки)."""
    f = RUN + '/cmd'; open(f, 'w').close()
    while True:
        s = open(f).read()
        if s.strip():
            open(f, 'w').close()
            if s.strip() == 'quit': return
            try: v = eval(s, globals())
            except Exception as e: v = repr(e)
            open(RUN + '/cmd.out', 'w').write(str(v) + '\n')
        time.sleep(0.3)


def bye():
    for p in procs:
        if p.poll() is None: p.kill()


import tests as _t   # noqa: E402  проверки лежат отдельно
if __name__ == '__main__':
    signal.signal(signal.SIGTERM, lambda *a: sys.exit(1)); atexit.register(bye)
    _t.load(sys.modules['__main__']); sys.exit(main())
