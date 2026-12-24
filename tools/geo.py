#!/usr/bin/env python3
"""geosite.dat и geoip.dat для пакета: игры, заблокированное в России и небольшие разделы.
Большие, китайские и иранские роутер скачает по одному, если на них сошлётся подписка или правило.
geo.py вход выход"""
import re, sys

LIMIT = 51200
KEEP = {'BLOCKED-IN-RU', 'RU'}
ALIEN = re.compile(r'(^|-)(CN|IR|IRAN)($|[-@])')


def sections(b):
    i = 0
    while i < len(b):
        start = i; i += 1; n = shift = 0
        while True:
            x = b[i]; i += 1; n |= (x & 127) << shift; shift += 7
            if x < 128: break
        yield b[i + 2:i + 2 + b[i + 1]].decode(), b[start:i + n]
        i += n


out = [d for code, d in sections(open(sys.argv[1], 'rb').read()) if code in KEEP or len(d) <= LIMIT and not ALIEN.search(code)]
open(sys.argv[2], 'wb').write(b''.join(out))
