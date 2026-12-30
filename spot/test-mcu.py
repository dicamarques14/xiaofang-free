#!/usr/bin/env python3
"""Tests mcu (built for the PC) against a simulated microcontroller. Usage: test-mcu.py path/to/mcu"""
import os, pty, select, shutil, signal, struct, subprocess, sys, tempfile, time, tty
M = 0xffffffff
KEY = [0x01234567, 0x89abcdef, 0x0badf00d, 0xfeedbeef]   # a made-up one, not the stock app's

def mx(z, y, s, e, p, k): return ((((z >> 5) ^ (y << 2 & M)) + ((y >> 3) ^ (z << 4 & M))) ^ ((s ^ y) + (k[(p & 3) ^ e] ^ z))) & M
def enc(b, k):
    v = list(struct.unpack('<4I', b)); s = 0; z = v[3]
    for _ in range(19):
        s = (s + 0x9E3779B9) & M; e = s >> 2 & 3
        for p in range(4): v[p] = (v[p] + mx(z, v[(p + 1) % 4], s, e, p, k)) & M; z = v[p]
    return struct.pack('<4I', *v)
def dec(b, k):
    v = list(struct.unpack('<4I', b)); s = 19 * 0x9E3779B9 & M; y = v[0]
    while s:
        e = s >> 2 & 3
        for p in (3, 2, 1, 0): v[p] = (v[p] - mx(v[p - 1], y, s, e, p, k)) & M; y = v[p]
        s = (s - 0x9E3779B9) & M
    return struct.pack('<4I', *v)
assert enc(bytes(range(16)), KEY).hex() == '7f5d1a4ad4f7efe2099df1d071d54c68' and dec(bytes.fromhex('7f5d1a4ad4f7efe2099df1d071d54c68'), KEY) == bytes(range(16))
# a pair recorded from a real camera holds that camera's session key, so it stays out of the repository
pair = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'private', 'real-pair.py')
if os.path.exists(pair): exec(open(pair).read())

def frame(cmd, data=b''): b = bytes([0xEF, len(data), cmd]) + data; return b + bytes([sum(b) & 255])

def run(binary, seconds, noise=False, refuse=False, forget_at=None, app_ok=True, dark_at=None, usr1_at=None, tell=False):
    m, s = pty.openpty(); tty.setraw(m); tty.setraw(s)
    d0 = tempfile.mkdtemp(); dark = False; seen = []
    app = tempfile.NamedTemporaryFile()
    app.seek(0x113da4); app.write(b'serialport_confirm\0\0' if app_ok else b'something else\0\0\0\0\0\0'); app.write(struct.pack('<4I', *KEY)); app.flush()
    p = subprocess.Popen([binary, os.ttyname(s), app.name, d0], stderr=subprocess.PIPE)
    uid = os.urandom(16); k = list(struct.unpack('<4I', enc(uid, KEY))); ch = b''; trusted = False
    r = dict(confirmed=0, feeds_trusted=0, feeds_ignored=0, bad=0, restarts=0); buf = b''; end = time.time() + seconds; t0 = time.time()
    def send(b): os.write(m, (b'\x00\xEF\x02' + frame(0x05) + frame(0x2B, b'x') if noise else b'') + b)
    while time.time() < end:
        el = time.time() - t0
        if forget_at and el > forget_at:
            trusted = False; forget_at = None
            if tell: send(frame(0x22))
        if dark_at and el > dark_at: dark = True; dark_at = None; send(frame(0x1F))
        if usr1_at and el > usr1_at: usr1_at = None; os.kill(int(open(d0 + '/mcu.pid').read()), signal.SIGUSR1)
        try: now = open(d0 + '/light').read().strip()
        except FileNotFoundError: now = None
        if not seen or seen[-1] != now: seen.append(now)
        if not select.select([m], [], [], 0.1)[0]: continue
        buf += os.read(m, 256)
        while len(buf) >= 4 and len(buf) >= buf[1] + 4:
            n = buf[1]; f, buf = buf[:n + 4], buf[n + 4:]; cmd, d = f[2], f[3:-1]
            if f[0] != 0xFE or sum(f[:-1]) & 255 != f[-1]: r['bad'] += 1; continue
            if cmd == 0x01: trusted = False; send(frame(0x02, uid))
            elif cmd == 0x0E: ch = os.urandom(16); send(frame(0x0F, ch))
            elif cmd == 0x0A: send(frame(0x0C if refuse or d != enc(ch, k) else 0x0B))
            elif cmd == 0x08: send(frame(0x09, dec(d, k)))
            elif cmd == 0x0B: trusted = True; r['confirmed'] += 1
            elif cmd == 0x0F:
                assert d == b'\x01\x16\x5a'
                send(frame(0x1F if dark else 0x0F)) if trusted else None
            elif cmd == 0x2A and d == b'\x00\x01': r['restarts'] += 1
            elif cmd == 0x2A:
                assert d == b'\x0b\xb8'
                if trusted: r['feeds_trusted'] += 1; send(frame(0x2B))
                else: r['feeds_ignored'] += 1
    r['bad'] += p.poll() is not None   # it must still be running
    p.kill(); r['light'] = seen; shutil.rmtree(d0); r['said'] = p.stderr.read().decode().replace('XF mcu: ', '').strip().split('\n'); os.close(m); os.close(s)
    return r

from concurrent.futures import ThreadPoolExecutor
tests = {
    'clean line':            (dict(seconds=13), lambda r: r['confirmed'] == 1 and r['feeds_trusted'] == 2 and not r['feeds_ignored']),
    'other frames between':  (dict(seconds=13, noise=True), lambda r: r['confirmed'] == 1 and r['feeds_trusted'] == 2),
    'refused: still feeds':  (dict(seconds=25, refuse=True), lambda r: r['confirmed'] == 0 and r['feeds_ignored'] >= 3 and any(s.startswith('refused') for s in r['said'])),
    'other app version':     (dict(seconds=27, app_ok=False), lambda r: r['confirmed'] == 0 and r['feeds_ignored'] >= 2),
    'dark, then told':       (dict(seconds=9, dark_at=4), lambda r: r['light'] == [None, 'day', 'night']),
    'restart asked':         (dict(seconds=8, usr1_at=4), lambda r: r['restarts'] == 1 and r['feeds_trusted'] == 1),
    'restart fails: feeds': (dict(seconds=34, usr1_at=4), lambda r: r['restarts'] == 1 and r['feeds_trusted'] >= 2),
    'no change: light stays': (dict(seconds=45), lambda r: r['light'] == [None, 'day'] and r['feeds_trusted'] >= 4),
    'told 22':               (dict(seconds=9, forget_at=5, tell=True), lambda r: r['confirmed'] == 2),
    'controller restarted':  (dict(seconds=35, forget_at=5), lambda r: r['confirmed'] == 2 and r['feeds_trusted'] >= 2),
}
with ThreadPoolExecutor(16) as ex: got = {n: ex.submit(run, sys.argv[1], **a) for n, (a, _) in tests.items()}
fail = 0
for n, (_, ok) in tests.items():
    r = got[n].result(); good = r['bad'] == 0 and ok(r); fail += not good
    print('PASS' if good else 'FAIL', n, r)
sys.exit(1 if fail else 0)
