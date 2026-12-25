"""Independent AVB + boot-image check for a recovery image (no device access)."""
import struct, sys, hashlib
from cryptography.hazmat.primitives.asymmetric.rsa import RSAPublicNumbers
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives import hashes
d = open(sys.argv[1], 'rb').read()
assert len(d) == 25165824 and d[:8] == b'ANDROID!'
f = d.rfind(b'AVBf'); _, _, orig, vbo, vbs = struct.unpack_from('>IIQQQ', d, f + 4)
vb = d[vbo:vbo + vbs]; assert vb[:4] == b'AVB0'
ablk, xblk = struct.unpack_from('>QQ', vb, 12); alg, = struct.unpack_from('>I', vb, 28)
hoff, hsz, soff, ssz, koff, ksz, moff, msz, doff, dsz, ri = struct.unpack_from('>11Q', vb, 32)
auth = vb[256:256 + ablk]; aux = vb[256 + ablk:256 + ablk + xblk]
pk = aux[koff:koff + ksz]; bits, = struct.unpack_from('>I', pk, 0); n = int.from_bytes(pk[8:8 + bits // 8], 'big')
signed = vb[:256] + aux
ok_hash = hashlib.sha256(signed).digest() == auth[hoff:hoff + hsz]
try:
    RSAPublicNumbers(65537, n).public_key().verify(auth[soff:soff + ssz], signed, padding.PKCS1v15(), hashes.SHA256()); ok_sig = True
except Exception: ok_sig = False
p = doff; ok_img = None
while p < doff + dsz:
    tag, nb = struct.unpack_from('>QQ', aux, p)
    if tag == 2:
        isz, = struct.unpack_from('>Q', aux, p + 16); pnl, sl, dl = struct.unpack_from('>III', aux, p + 56); q = p + 132
        name = aux[q:q + pnl]; salt = aux[q + pnl:q + pnl + sl]; dig = aux[q + pnl + sl:q + pnl + sl + dl]
        ok_img = hashlib.sha256(salt + d[:isz]).digest() == dig and isz == orig and name == b'recovery'
    p += 16 + nb
# boot image header consistency
ks, ka, rs, ra, ss, sa, ta, ps, hv, osv = struct.unpack_from('<10I', d, 8); rds, rdo = struct.unpack_from('<IQ', d, 1632); hs, = struct.unpack_from('<I', d, 1644); ds, da = struct.unpack_from('<IQ', d, 1648)
pg = lambda x: (x + ps - 1) // ps * ps
end = ps + pg(ks) + pg(rs) + pg(ss) + pg(rds) + pg(ds)
print(f"{sys.argv[1].split('/')[-1][:40]:40} sig={ok_sig} authhash={ok_hash} imagehash={ok_img} rollback={ri} key_sha1={hashlib.sha1(pk).hexdigest()[:12]} hv={hv} hs={hs} rdtbo_off_ok={rdo == ps + pg(ks) + pg(rs) + pg(ss)} payload_end={end} footer_orig={orig} fits={end <= vbo} zero_gap={not any(d[end:vbo])}")
