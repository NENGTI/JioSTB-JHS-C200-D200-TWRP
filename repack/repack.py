"""Repack franklin TWRP (JHSD200) for JHSC200: TWRP ramdisk + our stock recovery kernel/DTB/DTBO + our remote.tab1,
no flashimg on vbmeta/dtbo, AVB hash footer signed with a local RSA-2048 key. Offline only; never touches a device.
usage: repack.py twrp.img stock_recovery.img out.img key.pem"""
import struct, sys, gzip, hashlib, os
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa, padding

PART = 25165824
def hdr(d):
    f = dict(zip('ks ka rs ra ss sa ta ps hv osv'.split(), struct.unpack_from('<10I', d, 8)))
    f['rds'], f['rdo'] = struct.unpack_from('<IQ', d, 1632); f['hs'], = struct.unpack_from('<I', d, 1644)
    f['ds'], f['da'] = struct.unpack_from('<IQ', d, 1648); return f
def parts(d):
    h = hdr(d); ps = h['ps']; pg = lambda n: (n + ps - 1) // ps * ps; off = ps; out = {}
    for nm, k in (('kernel', 'ks'), ('ramdisk', 'rs'), ('second', 'ss'), ('rdtbo', 'rds'), ('dtb', 'ds')):
        out[nm] = d[off:off + h[k]]; off += pg(h[k])
    return h, out, off

def cpio_read(data):
    p = 0; ents = []
    while True:
        h = data[p:p + 110]; f = [int(h[6 + 8 * i:14 + 8 * i], 16) for i in range(13)]
        name = data[p + 110:p + 110 + f[11] - 1]; p = (p + 110 + f[11] + 3) & ~3
        body = data[p:p + f[6]]; p = (p + f[6] + 3) & ~3
        ents.append([h[:6], f, name, body])
        if name == b'TRAILER!!!': return ents
def cpio_write(ents):
    out = bytearray()
    for magic, f, name, body in ents:
        f = list(f); f[6] = len(body); f[11] = len(name) + 1
        out += magic + b''.join(b'%08X' % v for v in f) + name + b'\0'
        out += b'\0' * ((-len(out)) % 4); out += body; out += b'\0' * ((-len(out)) % 4)
    out += b'\0' * ((-len(out)) % 512); return bytes(out)

def avb_pubkey(pub):
    n = pub.public_numbers().n; bits = 2048; b = 2 ** 32
    n0inv = b - pow(n, -1, b); rr = pow(2 ** bits, 2, n)
    return struct.pack('>II', bits, n0inv) + n.to_bytes(256, 'big') + rr.to_bytes(256, 'big')

twrp, stock = open(sys.argv[1], 'rb').read(), open(sys.argv[2], 'rb').read()
th, tp, _ = parts(twrp); sh, sp, _ = parts(stock)
# ramdisk edits
ents = cpio_read(gzip.decompress(tp['ramdisk'])); sents = {e[2]: e[3] for e in cpio_read(gzip.decompress(sp['ramdisk']))}
done = set()
for e in ents:
    if e[2] == b'system/etc/remote.tab1':
        e[3] = sents[b'sbin/remote.tab1']; done.add('tab1')
    if e[2] == b'system/etc/twrp.flags':
        lines = []
        for l in e[3].split(b'\n'):
            if l.startswith((b'/vbmeta', b'/dtbo')): l = l.replace(b';flashimg=1', b'')
            lines.append(l)
        e[3] = b'\n'.join(lines); done.add('flags')
    if e[2] == b'ramdisk-files.sha256sum' or e[2] == b'ramdisk-files.txt':
        pass
assert done == {'tab1', 'flags'}, done
# JHSC200 safety service (BCB clear + optional hands-free return), modelled on the repo's franklin_diag services
SAFETY = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'jhsc200_safety.sh'), 'rb').read().replace(b'\r\n', b'\n')
RC_ADD = (b'\n# JHSC200 repack: clear a plain boot-recovery BCB after 40 s; optional test auto-return.\n'
          b'on boot\n    start jhsc200_safety\n\n'
          b'service jhsc200_safety /system/bin/sh /system/bin/jhsc200_safety.sh\n    disabled\n    oneshot\n    seclabel u:r:recovery:s0\n')
DISPLAY = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'jhsc200_display.sh'), 'rb').read().replace(b'\r\n', b'\n')
RC_ADD += (b'\n# JHSC200 repack: re-apply the preferred HDMI mode after systemcontrol drops to 480p.\n'
           b'on boot\n    start jhsc200_display\n\n'
           b'service jhsc200_display /system/bin/sh /system/bin/jhsc200_display.sh\n    disabled\n    oneshot\n    seclabel u:r:recovery:s0\n')
tmpl = next(e for e in ents if e[2] == b'system/bin/franklin_diag.sh')
maxino = max(e[1][0] for e in ents)
for k, (nm, body) in enumerate(((b'system/bin/jhsc200_safety.sh', SAFETY), (b'system/bin/jhsc200_display.sh', DISPLAY))):
    new_ent = [tmpl[0], list(tmpl[1]), nm, body]; new_ent[1][0] = maxino + 1 + k
    ents.insert(ents.index(tmpl) + 1 + k, new_ent)
for e in ents:
    if e[2] == b'init.recovery.amlogic.rc':
        assert b'jhsc200_safety' not in e[3]; e[3] = e[3].rstrip(b'\n') + b'\n' + RC_ADD; done.add('rc')
assert done == {'tab1', 'flags', 'rc'}, done
ramdisk = gzip.compress(cpio_write(ents), compresslevel=9, mtime=0)
# header: TWRP header fields, our kernel/dtb/second
ps = th['ps']; pg = lambda n: (n + ps - 1) // ps * ps
k, sec, dtb, rdt = sp['kernel'], sp['second'], sp['dtb'], tp['rdtbo']
H = bytearray(twrp[:ps])
struct.pack_into('<I', H, 8, len(k)); struct.pack_into('<I', H, 16, len(ramdisk)); struct.pack_into('<I', H, 24, len(sec))
struct.pack_into('<I', H, 1632, len(rdt)); struct.pack_into('<I', H, 1648, len(dtb))
# recovery_dtbo offset field = offset in image
off_rdt = ps + pg(len(k)) + pg(len(ramdisk)) + pg(len(sec)); struct.pack_into('<Q', H, 1636, off_rdt)
H[576:608] = b'\0' * 32  # id: recomputed below like mkbootimg (sha1 of components)
sha = hashlib.sha1()
for blob in (k, ramdisk, sec, rdt, dtb):
    sha.update(blob); sha.update(struct.pack('<I', len(blob)))
H[576:596] = sha.digest()
img = bytes(H) + b''.join(b + b'\0' * (pg(len(b)) - len(b)) for b in (k, ramdisk, sec, rdt, dtb))
# AVB hash footer, structure cloned from TWRP's own vbmeta
vb_off = twrp.rfind(b'AVBf'); _, _, orig, vbo, vbs = struct.unpack_from('>IIQQQ', twrp, vb_off + 4)
vb = bytearray(twrp[vbo:vbo + vbs])
ablk, xblk = struct.unpack_from('>QQ', vb, 12)
aux = bytearray(vb[256 + ablk:256 + ablk + xblk])
hoff, hsz, soff, ssz, koff, ksz, moff, msz, doff, dsz = struct.unpack_from('>10Q', vb, 32)
key = serialization.load_pem_private_key(open(sys.argv[4], 'rb').read(), None)
pk = avb_pubkey(key.public_key()); assert len(pk) == ksz; aux[koff:koff + ksz] = pk
# hash descriptor
p = doff
while p < doff + dsz:
    tag, nb = struct.unpack_from('>QQ', aux, p)
    if tag == 2:
        pnl, sl, dl = struct.unpack_from('>III', aux, p + 56); q = p + 132
        salt = bytes(aux[q + pnl:q + pnl + sl]); struct.pack_into('>Q', aux, p + 16, len(img))
        aux[q + pnl + sl:q + pnl + sl + dl] = hashlib.sha256(salt + img).digest()
    p += 16 + nb
hdrb = bytes(vb[:256]); sig = key.sign(hdrb + bytes(aux), padding.PKCS1v15(), hashes.SHA256())
auth = bytearray(ablk); auth[hoff:hoff + 32] = hashlib.sha256(hdrb + bytes(aux)).digest(); auth[soff:soff + 256] = sig
vbm = hdrb + bytes(auth) + bytes(aux)
vstart = (len(img) + 4095) // 4096 * 4096
assert vstart + len(vbm) <= PART - 64, ('too big', vstart + len(vbm))
out = bytearray(PART); out[:len(img)] = img; out[vstart:vstart + len(vbm)] = vbm
out[PART - 64:] = b'AVBf' + struct.pack('>IIQQQ', 1, 0, len(img), vstart, len(vbm)) + b'\0' * 28
open(sys.argv[3], 'wb').write(out)
print('kernel', len(k), 'ramdisk', len(ramdisk), 'dtb', len(dtb), 'image', len(img), 'vbmeta@', vstart, 'free', PART - 64 - vstart - len(vbm))
print('sha256', hashlib.sha256(out).hexdigest())
